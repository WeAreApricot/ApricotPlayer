import Foundation

/// Everything that survives a restart.
struct PodcastLibrary: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version = currentVersion
    var feeds: [PodcastFeed] = []
    var notificationsEnabled = false
    /// Identifiers of new episodes that wait for the shared download manager.
    var pendingDownloads: [String] = []
    /// Optional, because files of earlier versions do not have it.
    var refreshesOnLaunch: Bool?
    /// Podcasts that had a login and were not seen to open without one since. Optional as above.
    var formerLoginFeeds: Set<String>?

    /// Podcasts whose episodes are private, subscribed or not.
    var loginFeeds: Set<String> {
        Set(feeds.filter { $0.hasLogin == true }.map(\.id)).union(formerLoginFeeds ?? [])
    }
}
