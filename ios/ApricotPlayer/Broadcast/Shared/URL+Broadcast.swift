import Foundation

extension URL {
    var isWebAddress: Bool {
        guard let scheme = scheme?.lowercased(), let host = host(), !host.isEmpty else { return false }
        return scheme == "http" || scheme == "https"
    }

    /// An address with a login or a token: a user name, a query, or the
    /// Xtream form `/live/USER/PASS/123.ts`. The rule of the desktop player.
    var carriesLogin: Bool {
        if user() != nil || password() != nil { return true }
        if let query = query(), !query.isEmpty { return true }
        let segments = path(percentEncoded: true).split(separator: "/", omittingEmptySubsequences: false).dropFirst()
        return segments.enumerated().contains { index, segment in
            ["live", "movie", "series", "timeshift"].contains(segment) && segments.count >= index + 4
        }
    }

    /// Only where the address goes, for showing.
    var maskedAddress: String {
        "\(scheme ?? "https")://\(host() ?? "")/…"
    }

    func hasSameOrigin(as other: URL?) -> Bool {
        scheme?.lowercased() == other?.scheme?.lowercased() && host()?.lowercased() == other?.host()?.lowercased() && port == other?.port
    }

    static func web(_ text: String) -> URL? {
        guard let url = URL(string: text.trimmingCharacters(in: .whitespacesAndNewlines)), url.isWebAddress else { return nil }
        return url
    }

    /// The folder of Radio and IPTV data.
    static var broadcastDirectory: URL {
        applicationSupportDirectory.appending(path: "Broadcast", directoryHint: .isDirectory)
    }
}
