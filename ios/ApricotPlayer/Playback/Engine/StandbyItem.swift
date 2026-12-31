import AVFoundation

/// The next item, opened early in an engine of its own, so it can start without a pause.
@MainActor
final class StandbyItem {
    struct Unsuitable: Error {}

    let entryID: UUID
    /// The position expected when the item was opened. Another one by the time of the change makes it useless.
    let requestedStart: Double
    let engine: AVPlayer
    private(set) var start: Double
    private(set) var item: AVPlayerItem?
    private(set) var isLocalFile = false
    private(set) var duration = 0.0
    private(set) var isReady = false
    /// True when the engine already has the exact time at which it starts.
    var isScheduled = false
    var scopedURL: URL?
    var processor: AudioProcessor?
    var tags: ReplayGain?
    var task: Task<Void, Never>?

    init(entryID: UUID, start: Double, engine: AVPlayer) {
        self.entryID = entryID
        requestedStart = start
        self.start = start
        self.engine = engine
    }

    /// Opens the media far enough to know that it can follow a sound recording.
    func open(_ item: AVPlayerItem, isLocal: Bool) async throws {
        self.item = item
        isLocalFile = isLocal
        engine.replaceCurrentItem(with: item)
        while item.status == .unknown || engine.status == .unknown {
            // The item becomes ready within moments. A slow one keeps the ordinary opening.
            try await Task.sleep(for: .milliseconds(50))
        }
        let length = item.duration
        guard item.status == .readyToPlay, length.isNumeric, length.seconds > 0 else { throw Unsuitable() }
        // Video stays in one engine, because a new one would close Picture in Picture.
        guard try await item.asset.loadTracks(withMediaType: .video).isEmpty, item.presentationSize == .zero else {
            throw Unsuitable()
        }
        duration = length.seconds
        if start >= duration - 1 { start = 0 }
    }

    /// Moves to the start and fills the buffers.
    func preroll(at rate: Float) async throws {
        let tolerance = isLocalFile ? .zero : CMTime(value: 1, timescale: 4)
        _ = await engine.seek(
            to: CMTime(seconds: start, preferredTimescale: 600), toleranceBefore: tolerance, toleranceAfter: tolerance
        )
        try Task.checkCancellation()
        guard engine.rate == 0, engine.status == .readyToPlay, engine.currentItem?.status == .readyToPlay else { throw Unsuitable() }
        _ = await engine.preroll(atRate: rate)
        try Task.checkCancellation()
        isReady = true
    }

    func close() {
        task?.cancel()
        engine.cancelPendingPrerolls()
        engine.pause()
        engine.replaceCurrentItem(with: nil)
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }
}
