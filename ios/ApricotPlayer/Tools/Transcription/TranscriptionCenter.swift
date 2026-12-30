import Foundation
import Observation
import SwiftUI

/// Makes one transcript at a time. It is shared, so leaving the screen does not stop the work.
@MainActor
@Observable
final class TranscriptionCenter {
    enum Phase { case preparing, downloadingModel, transcribing }

    static let shared = TranscriptionCenter()

    private(set) var track: Track?
    private(set) var phase = Phase.preparing
    private(set) var fraction = 0.0
    /// Result of the last work and the recording it belongs to.
    private(set) var summary = ""
    private(set) var finishedTrackID: Track.ID?
    /// Grows whenever a saved transcript changes, so an open screen can read it again.
    private(set) var revision = 0
    /// Moving focus from the stop button to the summary already reads the result aloud.
    @ObservationIgnored var isStopFocused = false

    @ObservationIgnored private let store: TranscriptStore
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var background: ContinuedWork?
    @ObservationIgnored private var wasExpired = false
    @ObservationIgnored private var kept: [TranscriptCue] = []
    @ObservationIgnored private var words: [SpokenWord] = []
    @ObservationIgnored private var savedAt = ContinuousClock.now

    init(store: TranscriptStore = TranscriptStore()) { self.store = store }

    var isRunning: Bool { track != nil }

    /// Continues an unfinished transcript when `resumes` is set. Otherwise the first result replaces the old transcript.
    func start(_ track: Track, language: Locale, resumes: Bool, library: Library) {
        guard !isRunning else { return }
        self.track = track
        phase = .preparing
        fraction = 0
        summary = ""
        finishedTrackID = nil
        kept = []
        words = []
        wasExpired = false
        background = ContinuedWork(title: String(localized: "Prepisovanje govora"), subtitle: track.title) { [weak self] in
            self?.wasExpired = true
            self?.stop()
        }
        task = Task {
            do {
                try await transcribe(track, language: language, resumes: resumes, library: library)
                try save(track, language: language, isComplete: true)
                finish(track, String(localized: "Prepis je končan."))
            } catch {
                let isCancelled = error is CancellationError || Task.isCancelled
                try? save(track, language: language, isComplete: false)
                finish(track, isCancelled ? stoppedText : error.localizedDescription, success: false)
            }
        }
    }

    /// What is done so far stays saved.
    func stop() { task?.cancel() }

    private var stoppedText: String {
        if wasExpired { return TranscriptionError.interrupted.localizedDescription }
        return words.isEmpty ? String(localized: "Prepisovanje je ustavljeno.")
            : String(localized: "Prepisovanje je ustavljeno. Narejeni del je shranjen in ga lahko nadaljuješ.")
    }

    private func transcribe(_ track: Track, language: Locale, resumes: Bool, library: Library) async throws {
        let file = try await LocalAudio.open(track, library: library)
        let length = try await AudioExporter.duration(of: file)
        var start = 0.0
        if resumes, let progress = store.progress(trackID: track.id) {
            start = min(progress.position, length)
            kept = (try await store.load(trackID: track.id, localFile: nil) ?? []).filter { $0.start < start }
        }
        if try await !Transcriber.isModelInstalled(for: language) {
            phase = .downloadingModel
            try await Transcriber.installModel(for: language) { [weak self] in await self?.report($0) }
        }
        try Task.checkCancellation()
        phase = .transcribing
        report(start / max(length, 1))
        savedAt = .now
        try await Transcriber.run(file, language: language, from: start) { [weak self] words in
            await self?.receive(words, length: length, track: track, language: language)
        }
        guard !words.isEmpty || !kept.isEmpty else { throw TranscriptionError.noSpeech }
    }

    private func report(_ fraction: Double) {
        self.fraction = min(max(fraction, 0), 1)
        background?.report(self.fraction)
    }

    private func receive(_ new: [SpokenWord], length: Double, track: Track, language: Locale) {
        guard self.track?.id == track.id else { return }
        words += new
        if let end = new.last?.end { report(end / max(length, 1)) }
        // The system can end the app at any time during long work.
        if ContinuousClock.now - savedAt > .seconds(20) {
            savedAt = .now
            try? save(track, language: language, isComplete: false)
        }
    }

    private func save(_ track: Track, language: Locale, isComplete: Bool) throws {
        guard isComplete || !words.isEmpty else { return }
        let new = CueBuilder.cues(from: words)
        let cues = (kept + new).enumerated().map { TranscriptCue(id: $0, start: $1.start, end: $1.end, text: $1.text) }
        let position = words.map(\.end).max() ?? 0
        let progress = TranscriptProgress(language: language.identifier(.bcp47), position: position)
        try store.save(cues, trackID: track.id, progress: isComplete ? nil : progress)
    }

    private func finish(_ track: Track, _ text: String, success: Bool = true) {
        summary = text
        finishedTrackID = track.id
        self.track = nil
        task = nil
        words = []
        kept = []
        revision += 1
        background?.end(success: success)
        background = nil
        if !isStopFocused { AccessibilityNotification.Announcement(text).post() }
    }
}
