import Foundation

/// Everything on this iPhone that can be found, copied once for a search away from the main thread.
struct SearchCorpus: Sendable {
    /// Enough for a list one can go through; a longer query narrows the rest.
    static let limit = 200

    var tracks: [Track] = []
    var playlists: [(id: UUID, name: String)] = []
    var bookmarks: [Bookmark] = []
    var feeds: [PodcastFeed] = []
    var stations: [Station] = []

    @concurrent
    func search(_ text: String, sections: [SearchSection], catalogs: [(source: IPTVSource, channels: [IPTVChannel])]) async throws -> [SearchSection: [SearchHit]] {
        let terms = SearchTerms(text)
        var hits: [SearchSection: [SearchHit]] = [:]
        for section in sections where !section.isOnline {
            try Task.checkCancellation()
            hits[section] = Array(try find(section, terms, catalogs).prefix(Self.limit))
        }
        return hits
    }

    private func find(_ section: SearchSection, _ terms: SearchTerms, _ catalogs: [(source: IPTVSource, channels: [IPTVChannel])]) throws -> [SearchHit] {
        switch section {
        case .tracks:
            var seen = Set<String>()
            // Episodes of followed podcasts have their own section.
            let feedIDs = Set(feeds.map(\.id))
            let found = tracks.filter { track in
                let isFollowed = track.kind == .episode && PodcastEpisode.feedID(of: track.id).map(feedIDs.contains) == true
                return !isFollowed && terms.match(track.title, track.subtitle) && seen.insert(track.id).inserted
            }
            return terms.ranked(found, name: \.title).map(SearchHit.track)
        case .playlists:
            return playlists.filter { terms.match($0.name) }.map { .playlist($0.id) }
        case .bookmarks:
            let found = bookmarks.filter { terms.match($0.name, $0.track.title, $0.track.subtitle) }
            return terms.ranked(found, name: \.name).map { .bookmark($0.id) }
        case .feeds:
            return terms.ranked(feeds.filter { terms.match($0.title, $0.author) }, name: \.title).map { .feed($0.id) }
        case .episodes:
            var found: [PodcastEpisode] = []
            for feed in feeds {
                try Task.checkCancellation()
                found += feed.episodes.filter { terms.match($0.title, feed.title) && !terms.match(feed.title) }
            }
            found.sort { ($0.published ?? .distantPast) > ($1.published ?? .distantPast) }
            return terms.ranked(found, name: \.title).map { .episode($0.id) }
        case .stations:
            var seen = Set<String>()
            return stations.filter { terms.match($0.name, $0.tags) && seen.insert($0.id).inserted }.map(SearchHit.station)
        case .channels:
            var found: [SearchHit] = []
            for (source, channels) in catalogs {
                for (index, channel) in channels.enumerated() {
                    if index.isMultiple(of: 1000) { try Task.checkCancellation() }
                    if terms.match(channel.name) { found.append(.channel(channel, source)) }
                    if found.count == Self.limit { return found }
                }
            }
            return found
        case .onlinePodcasts, .onlineStations, .onlineVault: return []
        }
    }
}
