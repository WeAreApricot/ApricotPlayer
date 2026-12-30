import Foundation

/// A link of a channel list with the player options some lists add after a bar:
/// `https://…/live.m3u8|User-Agent=Name`.
struct PlaylistLink: Equatable {
    private static let agentName = "user-agent"

    var url: URL
    var userAgent: String?

    init(url: URL, userAgent: String?) {
        self.url = url
        self.userAgent = userAgent
    }

    init?(_ text: String, relativeTo base: URL? = nil) {
        let parts = text.split(separator: "|", maxSplits: 1).map(String.init)
        guard let first = parts.first, let url = URL(string: first.trimmed, relativeTo: base)?.absoluteURL else { return nil }
        self.url = url
        for option in (parts.count > 1 ? parts[1] : "").split(separator: "&") {
            guard let equals = option.firstIndex(of: "="), option[..<equals].lowercased() == Self.agentName else { continue }
            let value = String(option[option.index(after: equals)...]).trimmed
            userAgent = value.removingPercentEncoding ?? value
        }
    }

    /// The form in which a link is saved.
    var text: String {
        guard let userAgent, !userAgent.isEmpty else { return url.absoluteString }
        let value = userAgent.addingPercentEncoding(withAllowedCharacters: .alphanumerics) ?? userAgent
        return "\(url.absoluteString)|User-Agent=\(value)"
    }
}
