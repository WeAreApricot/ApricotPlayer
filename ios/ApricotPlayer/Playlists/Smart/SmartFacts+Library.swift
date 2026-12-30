import Foundation

extension SmartFacts {
    /// Tempos and the episodes of subscribed podcasts are read only for a list that needs them.
    @MainActor
    init(library: Library, downloads: Downloads, for list: SmartList? = nil) {
        let offline = downloads.items
        let contexts = list?.usesEpisodes == true
            ? PodcastStore.shared.contexts(of: Set(PodcastStore.shared.feeds.flatMap(\.episodes).map(\.id))) : []
        var seen = Set<String>()
        let tracks = (contexts.compactMap(\.track) + library.allTracks + offline).filter { seen.insert($0.id).inserted }
        self.init(
            tracks: tracks,
            counts: library.counts,
            favorites: Set(library.favorites.map(\.id)),
            later: Set(library.later.map(\.id)),
            downloaded: Set(offline.map(\.id)),
            // The player clears the position of whatever was played to the end.
            started: Set(library.positions.filter { $0.value > 0 }.keys),
            monthCounts: library.listening.monthCounts(at: .now),
            daysSince: library.listening.daysSince(at: .now),
            recency: Dictionary(library.history.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: min),
            tempos: list?.usesTempo == true ? Self.tempos(of: tracks) : [:],
            downloadAges: Dictionary(downloads.completed.compactMap { record in
                record.completedAt.map { (record.track.id, max(Date.now.timeIntervalSince($0), 0)) }
            }, uniquingKeysWith: min),
            episodes: Dictionary(contexts.map { ($0.id, $0.episode.isPlayed) }, uniquingKeysWith: { first, _ in first })
        )
    }

    @MainActor
    private static func tempos(of tracks: [Track]) -> [String: Double] {
        Dictionary(tracks.compactMap { track in
            TempoStore.shared.tempo(for: track.id).map { (track.id, $0.bpm) }
        }, uniquingKeysWith: { first, _ in first })
    }
}
