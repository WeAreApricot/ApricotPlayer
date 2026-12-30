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
}
