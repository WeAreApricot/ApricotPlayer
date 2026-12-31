import Foundation

/// Decides which automatic downloads start and which copies may go. It never chooses a copy that is
/// playing or half heard, and never one the user downloaded, except for removing after listening.
enum AutomaticDownloadRules {
    /// `protected` holds the tracks that are playing or half heard.
    static func removable(records: [DownloadRecord], feeds: [PodcastFeed], protected: Set<Track.ID>) -> Set<UUID> {
        var byFeed: [String: [DownloadRecord]] = [:]
        for record in records where record.state == .completed || record.state == .downloading {
            guard let feedID = PodcastEpisode.feedID(of: record.track.id) else { continue }
            byFeed[feedID, default: []].append(record)
        }
        var result = Set<UUID>()
        for feed in feeds {
            guard let records = byFeed[feed.id] else { continue }
            let ids = Set(records.map(\.track.id))
            let episodes = feed.episodes.filter { ids.contains($0.id) }
            let rule = feed.downloads
            let byTrack = Dictionary(records.map { ($0.track.id, $0) }) { first, _ in first }
            var kept = 0
            // Episodes are stored newest first.
            for episode in episodes {
                guard let record = byTrack[episode.id] else { continue }
                if rule.deletesAfterListening, isHeard(episode, since: record), !protected.contains(episode.id) {
                    result.insert(record.id)
                    continue
                }
                guard feed.downloadsAutomatically, rule.keepsLast > 0, record.isAutomatic == true else { continue }
                kept += 1
                if kept > rule.keepsLast, record.state == .completed, !protected.contains(episode.id) { result.insert(record.id) }
            }
        }
        return result
    }

    /// An episode heard before it was downloaded was saved to be heard again.
    private static func isHeard(_ episode: PodcastEpisode, since record: DownloadRecord) -> Bool {
        guard episode.isPlayed, let playedAt = episode.playedAt, let completedAt = record.completedAt else { return false }
        return playedAt > completedAt
    }

    /// Of the waiting episodes, those that still make sense: not heard, and not older than what would be kept.
    static func wanted(_ waiting: [(feed: PodcastFeed, episode: PodcastEpisode)]) -> [(feed: PodcastFeed, episode: PodcastEpisode)] {
        var counts: [String: Int] = [:]
        return waiting.filter { feed, episode in
            guard feed.downloadsAutomatically, !episode.isPlayed, episode.mediaURL != nil else { return false }
            counts[feed.id, default: 0] += 1
            return feed.downloads.keepsLast == 0 || counts[feed.id, default: 0] <= feed.downloads.keepsLast
        }
    }
}
