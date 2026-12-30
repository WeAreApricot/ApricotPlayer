import Foundation

/// One downloaded and parsed RSS or Atom document.
struct PodcastFeedDocument: Hashable, Sendable {
    var title = ""
    var author = ""
    var summary = ""
    var siteURL: URL?
    var artwork: URL?
    var episodes: [PodcastEpisode] = []
    var etag: String?
    var lastModified: String?
}
