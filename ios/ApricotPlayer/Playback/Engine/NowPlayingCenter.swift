import MediaPlayer

/// Publishes the current track to the lock screen. Media addresses are never included.
@MainActor
final class NowPlayingCenter {
    private var artworkURL: URL?
    private var artwork: MPMediaItemArtwork?
    private var artworkTask: Task<Void, Never>?

    func update(
        track: Track, detail: String?, elapsed: Double, duration: Double?,
        rate: Double, isRunning: Bool, isLive: Bool, isVideo: Bool
    ) {
        loadArtwork(from: track.artwork)
        var info: [String: Any] = [
            MPMediaItemPropertyTitle: detail ?? track.title,
            MPMediaItemPropertyArtist: detail == nil ? track.subtitle : track.title,
            MPNowPlayingInfoPropertyIsLiveStream: isLive,
            MPNowPlayingInfoPropertyPlaybackRate: isRunning ? rate : 0,
            MPNowPlayingInfoPropertyDefaultPlaybackRate: rate,
            MPNowPlayingInfoPropertyMediaType: (isVideo ? MPNowPlayingInfoMediaType.video : .audio).rawValue
        ]
        if let duration {
            info[MPMediaItemPropertyPlaybackDuration] = duration
            info[MPNowPlayingInfoPropertyElapsedPlaybackTime] = elapsed
        }
        if let artwork { info[MPMediaItemPropertyArtwork] = artwork }
        MPNowPlayingInfoCenter.default().nowPlayingInfo = info
    }

    func clear() {
        artworkTask?.cancel()
        artworkURL = nil
        artwork = nil
        MPNowPlayingInfoCenter.default().nowPlayingInfo = nil
    }

    private func loadArtwork(from url: URL?) {
        guard url != artworkURL else { return }
        artworkTask?.cancel()
        artworkURL = url
        artwork = nil
        guard let url else { return }
        artworkTask = Task {
            guard let data = await Self.data(from: url), let image = await Self.thumbnail(from: data),
                  !Task.isCancelled, artworkURL == url else { return }
            let artwork = Self.makeArtwork(image)
            self.artwork = artwork
            MPNowPlayingInfoCenter.default().nowPlayingInfo?[MPMediaItemPropertyArtwork] = artwork
        }
    }

    @concurrent
    private nonisolated static func data(from url: URL) async -> Data? {
        if url.isFileURL { return try? Data(contentsOf: url) }
        return try? await URLSession.shared.data(from: url).0
    }

    @concurrent
    private nonisolated static func thumbnail(from data: Data) async -> UIImage? {
        await UIImage(data: data)?.byPreparingThumbnail(ofSize: CGSize(width: 600, height: 600))
    }

    /// The system asks for the image on its own queue, so the closure must not belong to the main actor.
    private nonisolated static func makeArtwork(_ image: UIImage) -> MPMediaItemArtwork {
        MPMediaItemArtwork(boundsSize: image.size) { _ in image }
    }
}
