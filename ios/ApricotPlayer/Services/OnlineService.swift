import Foundation

enum OnlineService: String, CaseIterable {
    case youtube, spotify, soundCloud

    var name: String {
        switch self {
        case .youtube: "YouTube"
        case .spotify: "Spotify"
        case .soundCloud: "SoundCloud"
        }
    }

    var home: URL {
        switch self {
        case .youtube: URL(string: "https://www.youtube.com/")!
        case .spotify: URL(string: "https://open.spotify.com/")!
        case .soundCloud: URL(string: "https://soundcloud.com/")!
        }
    }

    func search(_ query: String) -> URL {
        switch self {
        case .youtube: home.appending(path: "results").appending(queryItems: [.init(name: "search_query", value: query)])
        case .spotify: home.appending(path: "search").appending(component: query)
        case .soundCloud: home.appending(path: "search").appending(queryItems: [.init(name: "q", value: query)])
        }
    }

    static func link(_ input: String) -> URL? {
        guard let url = URL(string: input.trimmingCharacters(in: .whitespacesAndNewlines)),
              of(url) != nil else { return nil }
        return url
    }

    static func of(_ url: URL) -> Self? {
        guard url.scheme?.lowercased() == "https", url.port == nil, !AddressPrivacy.carriesLogin(url) else { return nil }
        switch url.host()?.lowercased() {
        case "youtube.com", "www.youtube.com", "m.youtube.com", "music.youtube.com", "youtu.be": return .youtube
        case "open.spotify.com", "spotify.link", "spoti.fi": return .spotify
        case "soundcloud.com", "www.soundcloud.com", "m.soundcloud.com", "on.soundcloud.com": return .soundCloud
        default: return nil
        }
    }
}
