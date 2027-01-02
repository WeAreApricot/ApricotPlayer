import Foundation

/// A list that YouTube gives.
enum YouTubeSource: Hashable, Sendable {
    case search(String, YouTubeItem.Kind?)
    case popular
    case subscriptions
    case playlists
    case liked
    case playlist(YouTubeItem)
    case channel(YouTubeItem)
    case channelPlaylists(YouTubeItem)

    var title: String {
        switch self {
        case .search(let query, _): query
        case .popular: String(localized: "Trenutno priljubljene")
        case .subscriptions: String(localized: "Naročnine")
        case .playlists, .channelPlaylists: String(localized: "Seznami predvajanja")
        case .liked: String(localized: "Priljubljene")
        case .playlist(let item), .channel(let item): item.title
        }
    }

    /// Lists of the signed-in user.
    var isPersonal: Bool {
        switch self {
        case .subscriptions, .playlists, .liked: true
        default: false
        }
    }

    /// The same list on YouTube, for when it cannot be shown here.
    var link: URL {
        let home = OnlineService.youtube.home
        return switch self {
        case .search(let query, _): OnlineService.youtube.search(query)
        case .popular: home
        case .subscriptions: home.appending(path: "feed/channels")
        case .playlists: home.appending(path: "feed/playlists")
        case .liked: home.appending(path: "playlist").appending(queryItems: [.init(name: "list", value: "LL")])
        case .playlist(let item), .channel(let item): item.link
        case .channelPlaylists(let item): item.link.appending(path: "playlists")
        }
    }
}
