import Foundation

extension PodcastFeed {
    /// Adds missing data from another device without losing anything stored here.
    mutating func mergeImported(_ other: PodcastFeed) {
        if category.isEmpty { category = other.category }
        siteURL = siteURL ?? other.siteURL
        extra.merge(other.extra) { current, _ in current }

        var index = PodcastEpisodeIndex(other.episodes)
        for offset in episodes.indices {
            guard let match = index.take(episodes[offset]) else { continue }
            if match.isPlayed {
                episodes[offset].isPlayed = true
                episodes[offset].isNew = false
                episodes[offset].playedAt = [episodes[offset].playedAt, match.playedAt].compactMap(\.self).max()
                episodes[offset].playCount = max(episodes[offset].playCount, match.playCount)
            }
            episodes[offset].duration = episodes[offset].duration ?? match.duration
            episodes[offset].extra.merge(match.extra) { current, _ in current }
        }
        var known = Set(episodes.map(\.id))
        let missing = index.remaining.filter { known.insert($0.id).inserted }
        episodes = Array(Self.newestFirst(episodes + missing).prefix(Self.maximumEpisodes))
    }
}
