import Foundation

extension SmartFacts {
    @MainActor
    init(library: Library, downloads: Downloads) {
        let offline = downloads.items
        var seen = Set<String>()
        self.init(
            tracks: (library.allTracks + offline).filter { seen.insert($0.id).inserted },
            counts: library.counts,
            favorites: Set(library.favorites.map(\.id)),
            later: Set(library.later.map(\.id)),
            downloaded: Set(offline.map(\.id)),
            // The player clears the position of whatever was played to the end.
            started: Set(library.positions.filter { $0.value > 0 }.keys),
            monthCounts: library.listening.monthCounts(at: .now),
            daysSince: library.listening.daysSince(at: .now),
            recency: Dictionary(library.history.enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: min)
        )
    }
}
