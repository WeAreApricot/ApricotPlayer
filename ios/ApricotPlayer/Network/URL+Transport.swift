import Foundation

extension URL {
    private static let secretNames: Set<String> = [
        "token", "password", "pass", "pwd", "username", "user", "key", "apikey", "api_key", "auth", "access_token",
        "play_token", "secret", "signature", "sig", "session", "sid", "mac",
    ]

    var isSecure: Bool { scheme?.lowercased() == "https" }

    /// A user name, a password or a key, by the name of the field or by the
    /// Xtream form of the path. Ordinary queries of public media do not count.
    var holdsCredentials: Bool {
        if user() != nil || password() != nil || hasXtreamLogin { return true }
        let items = URLComponents(url: self, resolvingAgainstBaseURL: true)?.queryItems ?? []
        return items.contains { Self.secretNames.contains($0.name.lowercased()) && $0.value?.isEmpty == false }
    }

    /// `/live/USER/PASS/123.ts`, or the short `/USER/PASS/123`.
    var hasXtreamLogin: Bool {
        let segments = path(percentEncoded: true).split(separator: "/", omittingEmptySubsequences: false).dropFirst().map(String.init)
        if segments.enumerated().contains(where: { index, segment in
            ["live", "movie", "series", "timeshift"].contains(segment) && segments.count >= index + 4
        }) { return true }
        guard segments.count == 3, !segments[0].isEmpty, !segments[1].isEmpty else { return false }
        // A public file may be in a folder of its year and month.
        if segments[0].count == 4, segments[1].count <= 2, (segments[0] + segments[1]).allSatisfy(\.isNumber) { return false }
        let name = segments[2].split(separator: ".", omittingEmptySubsequences: false)
        return name.count <= 2 && !name[0].isEmpty && name[0].allSatisfy(\.isNumber)
            && (name.count == 1 || ["ts", "m3u8", "mkv", "mp4", "avi"].contains(name[1].lowercased()))
    }

    /// The same address over HTTPS. A port other than 80 stays, because many
    /// radio servers answer both ways on one port.
    var secureVariant: URL? {
        guard scheme?.lowercased() == "http", var parts = URLComponents(url: self, resolvingAgainstBaseURL: true) else { return nil }
        parts.scheme = "https"
        if parts.port == 80 { parts.port = nil }
        return parts.url
    }

    /// The server alone: what a consent and a remembered connection belong to.
    var authority: String {
        "\(host()?.lowercased() ?? ""):\(port ?? (isSecure ? 443 : 80))"
    }
}
