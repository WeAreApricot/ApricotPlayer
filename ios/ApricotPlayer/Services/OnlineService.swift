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

    static func embed(_ url: URL) -> URL? {
        guard of(url) == .youtube else { return nil }
        let query = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let parts = url.pathComponents.dropFirst()
        let id: String?
        if url.host()?.lowercased() == "youtu.be" { id = parts.first }
        else if ["shorts", "embed", "live"].contains(parts.first ?? "") { id = parts.dropFirst().first }
        else if parts.first == "watch" { id = query.first { $0.name == "v" }?.value }
        else { id = nil }
        let base = URL(string: "https://www.youtube-nocookie.com/embed/")!
        var items = [URLQueryItem(name: "playsinline", value: "1")]
        if let list = query.first(where: { $0.name == "list" })?.value, list.wholeMatch(of: /[A-Za-z0-9_-]{10,100}/) != nil {
            items.append(.init(name: "list", value: list))
        }
        if let id, id.wholeMatch(of: /[A-Za-z0-9_-]{11}/) != nil {
            return base.appending(component: id).appending(queryItems: items)
        }
        guard parts.first == "playlist", items.count == 2 else { return nil }
        return base.appending(component: "videoseries").appending(queryItems: items)
    }
}
