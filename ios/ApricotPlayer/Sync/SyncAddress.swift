import Foundation

/// Decides which addresses may leave the device. It follows `public_url` in
/// rust/crates/apricot-sync/src/profile.rs and is stricter for IPTV logins.
enum SyncAddress {
    private static let ignoredHosts = [
        "youtube.com", "youtu.be", "youtube-nocookie.com", "spotify.com", "soundcloud.com",
        // Needs the user's own sign-in on each device.
        "audiovault.net",
    ]
    private static let privateFolders: Set<String> = ["live", "movie", "series", "timeshift"]
    private static let privateRoots: Set<String> = [
        "live", "series", "movie", "get.php", "player_api.php", "xmltv.php",
    ]

    /// One spelling for one address, whether or not it may be shared.
    static func canonical(_ text: String) -> String? {
        guard var parts = URLComponents(string: text.trimmingCharacters(in: .whitespacesAndNewlines)),
              let scheme = parts.scheme?.lowercased(), !scheme.isEmpty else { return nil }
        parts.scheme = scheme
        if let host = parts.percentEncodedHost { parts.percentEncodedHost = host.lowercased() }
        if ["http", "https"].contains(scheme) {
            if parts.percentEncodedPath.isEmpty { parts.percentEncodedPath = "/" }
            if parts.port == (scheme == "http" ? 80 : 443) { parts.port = nil }
        }
        return parts.string
    }

    /// The canonical address if it is public, playable on both sides and
    /// carries no login. Everything else stays where it is.
    static func portable(_ text: String) -> String? {
        guard let address = canonical(text), let parts = URLComponents(string: address),
              parts.scheme == "http" || parts.scheme == "https",
              parts.user == nil, parts.password == nil,
              parts.query == nil, parts.fragment == nil,
              let host = parts.host, isPublic(host: host) else { return nil }
        let segments = parts.path.split(separator: "/", omittingEmptySubsequences: false)
            .dropFirst().map { $0.lowercased() }
        if let root = segments.first, privateRoots.contains(root) { return nil }
        if segments.contains("player_api.php") || segments.contains("get.php") { return nil }
        for (index, segment) in segments.enumerated()
        where privateFolders.contains(segment) && segments.count >= index + 4 {
            return nil
        }
        // The short Xtream form /USER/PASS/123.ts.
        if segments.count == 3, let stream = segments.last?.split(separator: ".").first,
           stream.allSatisfy(\.isNumber) {
            return nil
        }
        return address
    }

    /// Names and titles can hold an address too. A private one is not shared.
    static func isShareable(name: String) -> Bool {
        !name.contains("://") || portable(name) != nil
    }

    private static func isPublic(host: String) -> Bool {
        let host = host.lowercased()
        let labels = host.split(separator: ".", omittingEmptySubsequences: false)
        guard labels.count > 1, let top = labels.last, !top.isEmpty, top != "local",
              !host.contains(":"), !top.allSatisfy(\.isNumber), !top.hasPrefix("0x") else { return false }
        return !ignoredHosts.contains { host == $0 || host.hasSuffix(".\($0)") }
    }
}
