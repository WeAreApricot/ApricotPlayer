import Foundation
import Observation

/// Records the stream of one station. It is shared, so moving around the app
/// neither ends nor loses the recording.
@MainActor @Observable
final class StreamRecorder {
    enum State: Equatable { case idle, starting, recording(since: Date), saving }

    static let shared = StreamRecorder()

    private(set) var state = State.idle
    private(set) var station: Track?
    /// Why the last recording ended by itself. It is said once and stays readable until the next start.
    private(set) var problem: String?

    @ObservationIgnored private let capture: StreamCapture
    @ObservationIgnored private let drafts: URL
    @ObservationIgnored private let recordings: URL
    @ObservationIgnored private var draft: URL?
    @ObservationIgnored private var work: Task<Void, Never>?

    init(
        capture: StreamCapture = StreamCapture(),
        drafts: URL = .applicationSupportDirectory.appending(path: "StreamRecordingDrafts", directoryHint: .isDirectory),
        recordings: URL = ToolStorage.recordings
    ) {
        self.capture = capture
        self.drafts = drafts
        self.recordings = recordings
    }

    func start(_ station: Track, library: Library) {
        guard state == .idle else { return }
        state = .starting
        problem = nil
        self.station = station
        work = Task { [self] in
            var failure: (any Error)?
            do {
                let stream = try await Self.stream(of: station)
                try await capture.record(stream, into: drafts) { [weak self] file in await self?.began(file) }
            } catch {
                // The end the listener asked for is not a failure.
                if !Task.isCancelled { failure = error }
            }
            await finish(library: library, failure: failure)
        }
    }

    func stop() {
        guard state != .idle, state != .saving else { return }
        work?.cancel()
    }

    /// Waits for the end of the current recording.
    func finished() async {
        await work?.value
    }

    /// Recordings the app could not finish, for example because it was closed.
    func recoverDrafts(library: Library) async {
        guard state == .idle else { return }
        let files = (try? FileManager.default.contentsOfDirectory(at: drafts, includingPropertiesForKeys: nil)) ?? []
        for file in files { await save(file, station: String(localized: "Radio"), library: library) }
    }

    private static func stream(of station: Track) async throws -> StreamRequest {
        let request = try StreamRequest(station)
        if let ready = try StreamOpener.shared.ready(request) { return ready }
        return try await StreamOpener.shared.prepare(request)
    }

    private func began(_ file: URL) {
        draft = file
        guard state == .starting else { return }
        state = .recording(since: .now)
        BroadcastAnnouncement.post(String(localized: "Snemanje postaje se je začelo."))
    }

    private func finish(library: Library, failure: (any Error)?) async {
        state = .saving
        var saved: Track?
        if let draft { saved = await save(draft, station: station?.title ?? "", library: library) }
        let hadDraft = draft != nil
        draft = nil
        station = nil
        state = .idle
        if let failure {
            let reason = (failure as? any LocalizedError)?.errorDescription ?? StreamRecordingError.connection.localizedDescription
            report(saved.map { String(localized: "Snemanje se je ustavilo, posneti del pa je shranjen kot \($0.title).") } ?? reason)
        } else if let saved {
            BroadcastAnnouncement.post(String(localized: "Posnetek je shranjen v knjižnico: \(saved.title)."))
        } else if hadDraft {
            report(StreamRecordingError.cannotSave.localizedDescription)
        } else {
            BroadcastAnnouncement.post(String(localized: "Snemanje je preklicano."))
        }
    }

    private func report(_ text: String) {
        problem = text
        BroadcastAnnouncement.post(text)
    }

    @discardableResult
    private func save(_ file: URL, station: String, library: Library) async -> Track? {
        let created = (try? file.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
        let date = created.formatted(Date.FormatStyle(date: .numeric, time: .shortened, locale: Locale(identifier: "sl_SI")))
        guard let result = try? ToolStorage.moveIntoPlace(file, directory: recordings, title: "\(station), \(date)") else { return nil }
        let duration = try? await AudioExporter.duration(of: result)
        let track = ToolStorage.track(at: result, subtitle: String(localized: "Posnetek radia"), duration: duration)
        library.add(track)
        return track
    }
}
