import Foundation

/// The addresses of an Xtream server, made from the saved login.
struct XtreamAddress {
    private let base: URL
    private let username: String
    private let password: String

    init?(_ secret: IPTVSecret) {
        guard let url = URL.web(secret.address), var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        parts.query = nil
        parts.fragment = nil
        for suffix in ["/player_api.php", "/get.php", "/xmltv.php"] where parts.path.hasSuffix(suffix) {
            parts.path.removeLast(suffix.count)
        }
        while parts.path.hasSuffix("/") { parts.path.removeLast() }
        guard let base = parts.url else { return nil }
        self.base = base
        username = secret.username
        password = secret.password
    }

    private var login: [URLQueryItem] {
        [URLQueryItem(name: "username", value: username), URLQueryItem(name: "password", value: password)]
    }

    var guide: URL? {
        BroadcastHTTP.address(base.appending(path: "xmltv.php"), query: login)
    }

    func request(_ action: String, _ extra: [URLQueryItem] = []) -> URL? {
        BroadcastHTTP.address(base.appending(path: "player_api.php"), query: login + [URLQueryItem(name: "action", value: action)] + extra)
    }

    func stream(_ kind: ChannelKind, id: String, fileExtension: String) -> URL? {
        guard id.isProviderToken, fileExtension.isProviderToken else { return nil }
        let folder: String
        switch kind {
        case .live: folder = "live"
        case .movie: folder = "movie"
        case .episode: folder = "series"
        case .series: return nil
        }
        // A login may hold a slash or a percent sign; each is one segment.
        let allowed = CharacterSet.urlPathAllowed.subtracting(CharacterSet(charactersIn: "/;"))
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: true),
            let user = username.addingPercentEncoding(withAllowedCharacters: allowed),
            let secret = password.addingPercentEncoding(withAllowedCharacters: allowed)
        else { return nil }
        parts.percentEncodedPath += "/\(folder)/\(user)/\(secret)/\(id).\(fileExtension)"
        return parts.url
    }
}
