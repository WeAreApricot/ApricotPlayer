import Foundation

/// The size of a backup in numbers, for the preview.
struct BackupSummary: Equatable, Sendable {
    let tracks, favorites, later, history, playlists, bookmarks, positions, podcasts, episodesPlayed, stations, smartLists: Int

    init(_ contents: PhoneContents) {
        tracks = contents.library.tracks.count
        favorites = contents.library.favorites.count
        later = contents.library.later.count
        history = contents.library.history.count
        playlists = contents.library.playlists.count
        bookmarks = contents.library.bookmarks.count
        positions = contents.library.positions.count
        podcasts = contents.podcasts.feeds.count
        episodesPlayed = contents.podcasts.feeds.reduce(0) { $0 + $1.episodes.count(where: \.isPlayed) }
        stations = Set((contents.radio.favorites + contents.radio.myStations).map(\.id)).count
        smartLists = contents.smartLists.count
    }

    var rows: [(name: LocalizedStringResource, count: Int)] {
        [
            ("Datoteke in povezave", tracks), ("Priljubljene", favorites), ("Poslušaj pozneje", later), ("Zgodovina", history),
            ("Seznami predvajanja", playlists), ("Zaznamki", bookmarks), ("Shranjeni položaji", positions), ("Podkasti", podcasts),
            ("Poslušane epizode", episodesPlayed), ("Radijske postaje", stations), ("Pametni seznami", smartLists),
        ]
    }
}
