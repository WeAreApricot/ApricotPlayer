/// The results as they can be shown now. Deleted things are left out; renamed ones keep their row
/// even when the new name no longer matches, so the way back always leads to the same place.
@MainActor
struct SearchResults {
    let model: SearchModel
    let library: Library
    let downloads: Downloads
    let podcasts = PodcastStore.shared

    func hits(in section: SearchSection) -> [SearchHit] {
        let hits = model.hits[section] ?? []
        guard !hits.isEmpty else { return [] }
        switch section {
        case .tracks:
            let known = Dictionary((library.allTracks + downloads.items).map { ($0.id, $0) }) { first, _ in first }
            return hits.compactMap { hit in
                guard case .track(let track) = hit else { return nil }
                // A recording that is only in the history can leave it and still play; a deleted file cannot.
                return known[track.id].map(SearchHit.track) ?? (track.kind == .file ? nil : hit)
            }
        case .playlists:
            let known = Set(library.playlists.map(\.id))
            return hits.filter { if case .playlist(let id) = $0 { known.contains(id) } else { false } }
        case .bookmarks:
            let known = Set(library.bookmarks.map(\.id))
            return hits.filter { if case .bookmark(let id) = $0 { known.contains(id) } else { false } }
        case .feeds:
            return hits.filter { if case .feed(let id) = $0 { podcasts.feed(id) != nil } else { false } }
        case .episodes:
            return hits.filter { hit in
                guard case .episode(let id) = hit, let feedID = PodcastEpisode.feedID(of: id) else { return false }
                return podcasts.feed(feedID) != nil
            }
        default: return hits
        }
    }

    func stations(in sections: [SearchSection]) -> [StationRowItem] {
        Station.rows(sections.flatMap { model.hits[$0] ?? [] }.compactMap { if case .station(let station) = $0 { station } else { nil } })
    }

    func station(_ id: String) -> Station? {
        stations(in: [.stations, .onlineStations]).first { $0.id == id }?.station
    }

    var transcriptSources: [Track] {
        library.allTracks + downloads.items + podcasts.feeds.flatMap { feed in feed.episodes.compactMap { feed.track(for: $0) } }
    }
}
