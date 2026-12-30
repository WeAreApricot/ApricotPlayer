import Foundation

enum PodcastURL {
    /// Accepts only HTTP(S) addresses without embedded credentials, like the desktop app.
    static func remote(_ value: String?, relativeTo base: URL? = nil) -> URL? {
        guard let value = value?.trimmingCharacters(in: .whitespacesAndNewlines), !value.isEmpty,
              let url = URL(string: value, relativeTo: base)?.absoluteURL,
              isRemote(url) else { return nil }
        return url
    }

    static func isRemote(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), !host.isEmpty else { return false }
        return url.user() == nil && url.password() == nil
    }

    /// Understands typed addresses without a scheme and `feed:`, `pcast:` and `itpc:` links.
    static func userInput(_ value: String) -> URL? {
        var text = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !text.contains(where: \.isWhitespace) else { return nil }
        for scheme in ["feed:", "pcast:", "itpc:", "podcast:"] where text.lowercased().hasPrefix(scheme) {
            text = String(text.dropFirst(scheme.count))
            if text.hasPrefix("//") { text = "https:" + text }
            break
        }
        if !text.contains("://") { text = "https://" + text }
        guard let url = remote(text), let host = url.host(), host.contains(".") || host == "localhost" else { return nil }
        return url
    }

    /// Identity of a feed. HTTP and HTTPS variants of one address are one subscription.
    static func key(_ url: URL) -> String {
        guard var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return url.absoluteString }
        parts.scheme = nil
        parts.fragment = nil
        parts.host = parts.host?.lowercased()
        if parts.port == 80 || parts.port == 443 { parts.port = nil }
        var key = parts.string ?? url.absoluteString
        while key.hasPrefix("/") { key.removeFirst() }
        while key.hasSuffix("/") { key.removeLast() }
        return key
    }

    static func appleID(_ url: URL) -> String? {
        guard let host = url.host()?.lowercased(),
              host == "podcasts.apple.com" || host == "itunes.apple.com",
              let match = url.path().firstMatch(of: /\/id([0-9]+)/) else { return nil }
        return String(match.1)
    }
}
