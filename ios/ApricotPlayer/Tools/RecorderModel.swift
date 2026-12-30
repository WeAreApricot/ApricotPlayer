import AVFoundation
import Observation
import SwiftUI

/// Owns the only recording. It is shared, so moving around the app never ends or loses it.
@MainActor
@Observable
final class RecorderModel {
    enum State { case idle, starting, recording, paused, saving }

    static let shared = RecorderModel()

    private(set) var state = State.idle
    private(set) var elapsedSeconds = 0
    private(set) var drafts: [URL] = []
    private(set) var lastTrack: Track?
    private(set) var isPermissionDenied = false
    private(set) var pauseReason: String?
    var errorMessage: String?

    @ObservationIgnored private var recorder: AVAudioRecorder?
    @ObservationIgnored private var draft: URL?
    @ObservationIgnored private var monitor: Task<Void, Never>?

    private init() {}

    var isActive: Bool { recorder != nil }

    var statusText: String {
        switch state {
        case .idle: drafts.isEmpty ? "" : String(localized: "Nedokončano snemanje")
        case .starting: ""
        case .recording: String(localized: "Snema")
        case .paused: String(localized: "V premoru")
        case .saving: String(localized: "Shranjuje")
        }
    }

    func start(player: Player) async {
        guard state == .idle else { return }
        state = .starting
        isPermissionDenied = await !AVAudioApplication.requestRecordPermission()
        guard !isPermissionDenied else {
            state = .idle
            return
        }
        player.stop()
        do {
            try activateSession()
            try FileManager.default.createDirectory(at: ToolStorage.recordingDrafts, withIntermediateDirectories: true)
            // An ADTS stream has no index at the end, so it stays readable if the app is killed.
            let url = ToolStorage.recordingDrafts.appending(path: "\(UUID().uuidString).aac")
            let recorder = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatMPEG4AAC,
                AVSampleRateKey: 44_100,
                AVNumberOfChannelsKey: 1,
                AVEncoderBitRateKey: 128_000
            ])
            guard recorder.record() else {
                recorder.deleteRecording()
                throw AudioToolError.microphoneUnavailable
            }
            self.recorder = recorder
            draft = url
            elapsedSeconds = 0
            lastTrack = nil
            pauseReason = nil
            state = .recording
            startMonitoring()
        } catch {
            restoreSession()
            state = .idle
            errorMessage = error.localizedDescription
        }
    }

    func togglePause() {
        guard let recorder else { return }
        if state == .recording {
            recorder.pause()
            pauseReason = nil
            state = .paused
        } else if state == .paused {
            do {
                try activateSession()
                guard recorder.record() else { throw AudioToolError.microphoneUnavailable }
                pauseReason = nil
                state = .recording
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    func finish(library: Library) async {
        guard let recorder, let draft, state == .recording || state == .paused else { return }
        state = .saving
        endRecorder(recorder)
        await save(draft, library: library)
    }

    func refreshDrafts() {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: ToolStorage.recordingDrafts, includingPropertiesForKeys: [.creationDateKey]
        )) ?? []
        drafts = files.filter { $0.lastPathComponent != draft?.lastPathComponent }
            .sorted { Self.date(of: $0) > Self.date(of: $1) }
    }

    func recover(_ url: URL, library: Library) async {
        guard state == .idle else { return }
        state = .saving
        await save(url, library: library)
    }

    func discard(_ url: URL) {
        do {
            try FileManager.default.removeItem(at: url)
        } catch {
            errorMessage = error.localizedDescription
        }
        refreshDrafts()
    }

    static func date(of url: URL) -> Date {
        (try? url.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .distantPast
    }

    /// Writes the finished M4A first and only then removes the draft.
    private func save(_ url: URL, library: Library) async {
        let date = Self.date(of: url).formatted(
            Date.FormatStyle(date: .numeric, time: .shortened, locale: Locale(identifier: "sl_SI"))
        )
        do {
            let result = try await AudioExporter.export(ExportRequest(
                source: url,
                directory: ToolStorage.recordings,
                title: String(localized: "Posnetek \(date)"),
                quality: .high
            ))
            let duration = try? await AudioExporter.duration(of: result)
            let track = ToolStorage.track(at: result, subtitle: String(localized: "Snemalnik"), duration: duration)
            library.add(track)
            lastTrack = track
            try? FileManager.default.removeItem(at: url)
        } catch {
            errorMessage = error.localizedDescription
        }
        draft = nil
        state = .idle
        refreshDrafts()
    }

    private func endRecorder(_ recorder: AVAudioRecorder) {
        monitor?.cancel()
        monitor = nil
        recorder.stop()
        self.recorder = nil
        pauseReason = nil
        restoreSession()
    }

    /// Calls, lost inputs and other audio in the app all stop the recorder without going through `togglePause`.
    private func startMonitoring() {
        monitor = Task {
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(250))
                guard !Task.isCancelled, let recorder else { return }
                if recorder.isRecording {
                    elapsedSeconds = Int(recorder.currentTime)
                } else if state == .recording {
                    state = .paused
                    let reason = String(localized: "Sistem je prekinil snemanje. Posneto je ohranjeno. Izberi Nadaljuj ali Končaj.")
                    pauseReason = reason
                    AccessibilityNotification.Announcement(reason).post()
                }
            }
        }
    }

    private func activateSession() throws {
        let session = AVAudioSession.sharedInstance()
        // VoiceOver keeps using the loudspeaker or connected headphones instead of the earpiece.
        try session.setCategory(.playAndRecord, options: [.defaultToSpeaker, .allowBluetoothA2DP])
        try session.setAllowHapticsAndSystemSoundsDuringRecording(true)
        try session.setActive(true)
    }

    private func restoreSession() {
        let session = AVAudioSession.sharedInstance()
        // If the player has taken over the session, ending it here would stop playback.
        guard session.category == .playAndRecord else { return }
        try? session.setActive(false, options: .notifyOthersOnDeactivation)
        try? session.setCategory(.playback)
    }
}
