import AVFoundation
import Observation

/// Plays a short processed sample outside the main player, so it never enters the listening history.
@MainActor
@Observable
final class EffectsPreview {
    private(set) var isActive = false
    private(set) var errorMessage: String?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var runID = UUID()

    func start(_ unresolved: ExportRequest, at position: Double, library: Library) {
        stop()
        let id = UUID()
        runID = id
        isActive = true
        errorMessage = nil
        task = Task {
            let folder = URL.temporaryDirectory.appending(path: "ApricotPreview-\(id.uuidString)", directoryHint: .isDirectory)
            defer { try? FileManager.default.removeItem(at: folder) }
            do {
                let request = try await unresolved.resolved(in: library)
                let duration = try await AudioExporter.duration(
                    of: LocalFile(url: request.source, scope: request.scope, segment: request.segment)
                )
                var sample = request
                sample.directory = folder
                sample.title = "preview"
                sample.format = .wav
                sample.start = position < duration - 1 ? position : 0
                sample.end = min(sample.start + 15 * request.effects.tempo, duration)
                let url = try await AudioExporter.export(sample)
                let session = AVAudioSession.sharedInstance()
                try session.setCategory(.playback)
                try session.setActive(true)
                let audio = try AVAudioPlayer(contentsOf: url)
                defer { audio.stop() }
                audio.play()
                while audio.isPlaying { try await Task.sleep(for: .milliseconds(100)) }
            } catch is CancellationError {
                // Stopping early is not an error.
            } catch {
                if runID == id { errorMessage = error.localizedDescription }
            }
            if runID == id { isActive = false }
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        runID = UUID()
        isActive = false
    }
}
