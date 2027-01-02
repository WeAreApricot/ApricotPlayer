import Foundation

/// A list that Spotify gives.
enum SpotifySource: Hashable, Sendable {
    case search(String, SpotifyItem.Kind?)
    /// What the user saved: tracks, albums, shows, episodes, playlists or artists.
    case library(SpotifyItem.Kind)
    case recent
    case top
    case queue
    /// Inside an album, a playlist, a show or an artist.
    case inside(SpotifyItem)

    var title: String {
        switch self {
        case .search(let query, _): query
        case .library(let kind): String(localized: kind.plural)
        case .recent: String(localized: "Nedavno predvajano")
        case .top: String(localized: "Najbolj poslušano")
        case .queue: String(localized: "Čakalna vrsta")
        case .inside(let item): item.title
        }
    }

    /// The same list in Spotify.
    var link: URL {
        let home = OnlineService.spotify.home
        return switch self {
        case .search(let query, _): OnlineService.spotify.search(query)
        case .library(.track): home.appending(path: "collection/tracks")
        case .library: home.appending(path: "collection")
        case .recent, .top, .queue: home
        case .inside(let item): item.link
        }
    }
}
