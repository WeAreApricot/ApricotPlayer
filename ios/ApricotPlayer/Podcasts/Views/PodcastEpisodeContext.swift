import Foundation

/// An episode with the feed facts it needs, also usable before subscribing.
struct PodcastEpisodeContext: Identifiable, Hashable, Sendable {
    var episode: PodcastEpisode
    var feedID: String
    var feedTitle: String
    var feedArtwork: URL?
    var isSubscribed: Bool

    var id: String { episode.id }
    var track: Track? { episode.track(feedTitle: feedTitle, feedArtwork: feedArtwork) }

    init(_ episode: PodcastEpisode, feed: PodcastFeed) {
        self.episode = episode
        feedID = feed.id
        feedTitle = feed.title
        feedArtwork = feed.artwork
        isSubscribed = true
    }

    init(_ episode: PodcastEpisode, podcast: DirectoryPodcast) {
        self.episode = episode
        feedID = podcast.id
        feedTitle = podcast.title
        feedArtwork = podcast.artwork
        isSubscribed = false
    }
}
