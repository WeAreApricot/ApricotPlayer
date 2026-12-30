import AVFoundation
import Foundation
import Testing
@testable import ApricotPlayer

/// An isolated, muted player with its own library, settings and short generated recordings.
@MainActor
final class PlaybackFixture {
    let folder = PlaybackFixture.folder()
    let library: Library
    let defaults: UserDefaults
    let player: Player
    private let suite = "playback-tests-\(UUID().uuidString)"

    init(configure: (inout PlaybackPreferences) -> Void = { _ in }) throws {
        library = Library(file: folder.appending(path: "library.json"))
        defaults = try #require(UserDefaults(suiteName: suite))
        var preferences = PlaybackPreferences()
        preferences.rewindAfterPause = 0
        configure(&preferences)
        preferences.save(to: defaults)
        player = Player(library: library, store: PlaybackSessionStore(fileURL: folder.appending(path: "queue.json")), defaults: defaults)
        player.engine.isMuted = true
    }

    nonisolated static func folder() -> URL {
        let url = URL.temporaryDirectory.appending(path: "playback-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// A second player over the same files, as after the app starts again.
    func relaunched() -> Player {
        let next = Player(library: library, store: PlaybackSessionStore(fileURL: folder.appending(path: "queue.json")), defaults: defaults)
        next.engine.isMuted = true
        return next
    }

    /// Writes a tone, with an optional silent middle part.
    func recording(_ name: String, seconds: Double, silence: Range<Double>? = nil) throws -> Track {
        let url = folder.appending(path: "\(name).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 8000, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 8000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16
        ])
        let frames = AVAudioFrameCount(seconds * 8000)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: frames))
        buffer.frameLength = frames
        let samples = try #require(buffer.floatChannelData)[0]
        for index in 0..<Int(frames) {
            let time = Double(index) / 8000
            samples[index] = silence?.contains(time) == true ? 0 : Float(sin(time * 440 * 2 * .pi) * 0.3)
        }
        try file.write(from: buffer)
        return Track(title: name, url: url, kind: .file)
    }

    func close() {
        player.stop()
        library.flush()
        defaults.removePersistentDomain(forName: suite)
        try? FileManager.default.removeItem(at: folder)
    }

    func wait(_ comment: Comment, timeout: Duration = .seconds(20), until condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + timeout
        while !condition() {
            guard ContinuousClock.now < deadline else {
                Issue.record("Timed out: \(comment)")
                throw CancellationError()
            }
            try await Task.sleep(for: .milliseconds(20))
        }
    }
}
