import Foundation

struct PodcastFeed: Identifiable, Hashable, Codable, Sendable {
    static let maximumEpisodes = 5000
    /// Raise it when the parser starts to read more, so an unchanged feed is read once again.
    static let currentParserRevision = 2

    var id: String
    var url: URL
    var title: String
    var author = ""
    var summary = ""
    var siteURL: URL?
    var artwork: URL?
    var category = ""
    var episodes: [PodcastEpisode] = []
    var lastChecked: Date?
    var createdAt: Date?
    var lastError = ""
    var notifies = true
    var downloadsAutomatically = false
    var etag: String?
    var lastModified: String?
    // Added after the first release; optional, so an older file still opens.
    var downloadRule: PodcastDownloadRule?
    var episodeOrder: PodcastEpisodeOrder?
    /// The login itself is in the Keychain.
    var hasLogin: Bool?
    /// Which version of the parser read the feed.
    var parserRevision: Int?
    var extra: [String: PodcastJSONValue] = [:]

    init(url: URL, title: String = "", category: String = "", createdAt: Date? = nil) {
        id = PodcastURL.key(url)
        self.url = url
        self.title = title.isEmpty ? url.host() ?? url.absoluteString : title
        self.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
        self.createdAt = createdAt
    }

    var unplayedCount: Int { episodes.count { !$0.isPlayed } }

    func track(for episode: PodcastEpisode) -> Track? {
        episode.track(feedTitle: title, feedArtwork: artwork)
    }

    /// Merges a downloaded document. Listening state survives, and episodes that the
    /// publisher dropped from the feed stay in the archive. Returns the new episodes.
    mutating func apply(_ document: PodcastFeedDocument, now: Date) -> [PodcastEpisode] {
        let hasBaseline = lastChecked != nil || !episodes.isEmpty
        if !document.title.isEmpty { title = document.title }
        author = document.author
        summary = document.summary
        siteURL = document.siteURL ?? siteURL
        artwork = document.artwork ?? artwork
        etag = document.etag
        lastModified = document.lastModified
        lastChecked = now
        lastError = ""
        parserRevision = Self.currentParserRevision

        var index = PodcastEpisodeIndex(episodes)
        let newestKnown = episodes.compactMap(\.published).max()
        let matches = document.episodes.map { index.take($0) }
        let firstKnown = matches.firstIndex { $0 != nil } ?? 0
        var newEpisodes: [PodcastEpisode] = []
        var usedIDs = Set(episodes.map(\.id))
        var merged: [PodcastEpisode] = []

        for (offset, fresh) in document.episodes.enumerated() {
            var episode = fresh
            if let old = matches[offset] {
                episode.id = old.id
                episode.isPlayed = old.isPlayed
                episode.playedAt = old.playedAt
                episode.playCount = old.playCount
                episode.isNew = old.isNew
                episode.dismissedPosition = old.dismissedPosition
                episode.duration = fresh.duration ?? old.duration
                episode.extra = old.extra.merging(fresh.extra) { _, new in new }
            } else {
                guard usedIDs.insert(episode.id).inserted else { continue }
                // An extended back catalogue is not news.
                let isLater = if let published = episode.published, let newestKnown {
                    published > newestKnown
                } else {
                    offset < firstKnown || episodes.isEmpty
                }
                episode.isNew = hasBaseline && isLater
                if episode.isNew { newEpisodes.append(episode) }
            }
            merged.append(episode)
        }
        episodes = Array(Self.newestFirst(merged + index.remaining).prefix(Self.maximumEpisodes))
        return newEpisodes
    }

    static func newestFirst(_ episodes: [PodcastEpisode]) -> [PodcastEpisode] {
        episodes.enumerated().sorted { left, right in
            let first = left.element.published ?? .distantPast
            let second = right.element.published ?? .distantPast
            return first == second ? left.offset < right.offset : first > second
        }.map(\.element)
    }
}
