import Foundation

struct DirectoryPodcast: Identifiable, Hashable, Sendable {
    var title: String
    var author: String
    var genre: String
    var episodeCount: Int
    var feedURL: URL
    var pageURL: URL?
    var artwork: URL?

    var id: String { PodcastURL.key(feedURL) }
}
