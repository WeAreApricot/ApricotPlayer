import Foundation

/// A Stalker portal session. Its token is never saved.
struct StalkerPortal {
    let secret: IPTVSecret
    let client: IPTVClient

    static func isValidMAC(_ mac: String) -> Bool {
        let pairs = mac.split(separator: ":", omittingEmptySubsequences: false)
        return pairs.count == 6 && pairs.allSatisfy { $0.count == 2 && $0.allSatisfy { $0.isASCII && $0.isHexDigit } }
    }

    func channels() async throws -> [IPTVChannel] {
        let token = try await start()
        let genres = try await ask("itv", "get_genres", token: token) as? [[String: Any]] ?? []
        var groups: [String: String] = [:]
        for genre in genres { groups[IPTVClient.text(genre["id"])] = IPTVClient.text(genre["title"]) }
        let answer = try await ask("itv", "get_all_channels", token: token)
        guard let items = (answer as? [String: Any])?["data"] as? [[String: Any]] ?? answer as? [[String: Any]] else {
            throw IPTVError.invalidData
        }
        var seen = Set<String>()
        let channels = items.compactMap { item -> IPTVChannel? in
            let id = IPTVClient.text(item["id"])
            guard !id.isEmpty, seen.insert(id).inserted else { return nil }
            return IPTVChannel(
                id: id, name: IPTVChannel.shown(IPTVClient.text(item["name"])), group: groups[IPTVClient.text(item["tv_genre_id"])] ?? "",
                number: IPTVClient.text(item["number"]), guideID: IPTVClient.text(item["xmltv_id"]), link: IPTVClient.text(item["cmd"]))
        }
        guard !channels.isEmpty else { throw IPTVError.noChannels }
        return channels
    }

    /// Portal links expire, so one is made just before playing.
    func link(for command: String) async throws -> URL {
        let token = try await start()
        let answer = try await ask("itv", "create_link", token: token, [URLQueryItem(name: "cmd", value: command)]) as? [String: Any]
        guard let url = Self.address(in: IPTVClient.text(answer?["cmd"])) else { throw IPTVError.noPlaybackLink }
        return url
    }

    /// `ffmpeg http://…` or only the address. A local address belongs to a
    /// set-top box and plays nowhere else.
    static func address(in command: String) -> URL? {
        guard let word = command.split(separator: " ").last, let url = URL.web(String(word)), let host = url.host() else { return nil }
        return ["localhost", "127.0.0.1"].contains(host) ? nil : url
    }

    static func cookie(for mac: String) -> String {
        "mac=\(mac.replacing(":", with: "%3A")); stb_lang=en; timezone=UTC"
    }

    private func start() async throws -> String {
        guard Self.isValidMAC(secret.mac) else { throw IPTVError.invalidMAC }
        guard let answer = try await ask("stb", "handshake", token: nil) as? [String: Any],
            case let token = IPTVClient.text(answer["token"]), !token.isEmpty
        else { throw IPTVError.portalRefused }
        _ = try await ask("stb", "get_profile", token: token, [
            URLQueryItem(name: "stb_type", value: "MAG254"), URLQueryItem(name: "hd", value: "1"),
            URLQueryItem(name: "auth_second_step", value: "1"),
        ])
        return token
    }

    private func ask(_ type: String, _ action: String, token: String?, _ extra: [URLQueryItem] = []) async throws -> Any {
        guard let base = URL.web(secret.address), var parts = URLComponents(url: base, resolvingAgainstBaseURL: true) else {
            throw IPTVError.needsWebAddress
        }
        if !parts.path.hasSuffix("load.php") {
            while parts.path.hasSuffix("/") { parts.path.removeLast() }
            if parts.path.hasSuffix("/c") { parts.path.removeLast(2) }
            parts.path += "/server/load.php"
        }
        guard let address = parts.url else { throw IPTVError.needsWebAddress }
        var headers = ["Cookie": Self.cookie(for: secret.mac)]
        if let token { headers["Authorization"] = "Bearer \(token)" }
        let query = [URLQueryItem(name: "type", value: type), URLQueryItem(name: "action", value: action), URLQueryItem(name: "JsHttpRequest", value: "1-xml")]
        let answer = try await client.json(BroadcastHTTP.address(address, query: query + extra), secret, headers: headers)
        return (answer as? [String: Any])?["js"] ?? answer
    }
}
