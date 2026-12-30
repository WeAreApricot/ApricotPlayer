import Foundation

/// Hands new episodes to the download manager and applies the rules of each podcast.
/// The app calls it after a refresh, when the playing track changes and before it leaves the screen.
@MainActor
final class AutomaticDownloads {
    static let shared = AutomaticDownloads(podcasts: .shared, downloads: .shared)

    private let podcasts: PodcastStore
    private let downloads: Downloads
    private let limit: @MainActor () -> Int64?

    init(podcasts: PodcastStore, downloads: Downloads, limit: @escaping @MainActor () -> Int64? = { DownloadLimit.bytes() }) {
        self.podcasts = podcasts
        self.downloads = downloads
        self.limit = limit
    }

    func run(positions: [String: Double], current: Track.ID?) {
        guard podcasts.isLoaded else { return }
        removeUnneeded(positions: positions, current: current)
        guard !podcasts.library.pendingDownloads.isEmpty else { return }
        startWaiting()
        // The new episodes can push the oldest ones over the number to keep.
        removeUnneeded(positions: positions, current: current)
    }

    /// The whole background visit: reads feeds, starts transfers and saves before the system suspends the app.
    func runInBackground(positions: [String: Double], current: Track.ID?) async {
        await PodcastBackgroundRefresh.run(store: podcasts)
        run(positions: positions, current: current)
        await podcasts.flush()
    }

    private func removeUnneeded(positions: [String: Double], current: Track.ID?) {
        guard !downloads.records.isEmpty else { return }
        let heard = Set(podcasts.feeds.lazy.flatMap(\.episodes).filter(\.isPlayed).map(\.id))
        var protected = Set(positions.filter { $0.value > 0 && !heard.contains($0.key) }.keys)
        if let current { protected.insert(current) }
        downloads.remove(AutomaticDownloadRules.removable(records: downloads.records, feeds: podcasts.feeds, protected: protected))
    }

    /// Also called when the limit changes.
    func startWaiting() {
        guard podcasts.isLoaded, !podcasts.library.pendingDownloads.isEmpty else { return }
        let waiting = podcasts.pendingDownloads
        let wanted = AutomaticDownloadRules.wanted(waiting)
        // Episodes that no longer exist, were heard or are too old do not wait any more.
        var settled = Set(podcasts.library.pendingDownloads).subtracting(wanted.map(\.episode.id))
        for (feed, episode) in wanted {
            guard let track = feed.track(for: episode) else { continue }
            if let limit = limit(), downloads.automaticCapacity + Downloads.expectedSize(of: track) > limit { continue }
            if downloads.startAutomatically(track, wifiOnly: feed.downloads.wifiOnly) { settled.insert(episode.id) }
        }
        podcasts.settleDownloads(settled)
    }
}
