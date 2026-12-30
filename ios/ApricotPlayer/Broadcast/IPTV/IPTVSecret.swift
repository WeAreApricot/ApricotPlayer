import Foundation

/// The private part of a source, kept in the Keychain.
struct IPTVSecret: Codable, Equatable, Sendable {
    var address = ""
    /// Permission for a playlist or guide chosen in Files.
    var playlistBookmark: Data?
    var username = ""
    var password = ""
    var mac = ""
    var guideAddress = ""
    var guideBookmark: Data?
    var usesProviderGuide = true
    /// Only kept for sources saved by older versions: iOS plays live channels as HLS alone.
    var prefersHLS = true
    var httpAnswer: HTTPAnswer?

    private var server: String { URL.web(address)?.authority ?? "file" }

    var allowsHTTP: Bool { httpAnswer == HTTPAnswer(server: server, isAllowed: true) }
    var isHTTPAnswered: Bool { httpAnswer?.server == server }

    /// The answer as a switch of the form.
    var allowsHTTPChoice: Bool {
        get { allowsHTTP }
        set { answerHTTP(newValue) }
    }

    mutating func answerHTTP(_ isAllowed: Bool) {
        httpAnswer = HTTPAnswer(server: server, isAllowed: isAllowed)
    }

    /// The rule for an address of the provider. Portals know the listener by the MAC address.
    func rule(for url: URL) -> TransportRule {
        !username.isEmpty || !mac.isEmpty || url.carriesLogin ? .login(allowsHTTP: allowsHTTP) : .open
    }

    /// A guide from elsewhere gets no login.
    func guideRule(for url: URL) -> TransportRule {
        url.carriesLogin ? .login(allowsHTTP: allowsHTTP) : .open
    }

    /// Whether an address of the form would send a login over HTTP that is not confirmed.
    var needsHTTPAnswer: Bool {
        if playlistBookmark == nil, let url = URL.web(address), !rule(for: url).permits(url) { return true }
        if guideBookmark == nil, let url = URL.web(guideAddress), !guideRule(for: url).permits(url) { return true }
        return false
    }

    /// The guide of an Xtream provider is at a known address.
    func guideURL(kind: IPTVSourceKind) -> URL? {
        if !guideAddress.trimmed.isEmpty { return URL.web(guideAddress) }
        guard kind == .xtream, usesProviderGuide, let base = XtreamAddress(self) else { return nil }
        return base.guide
    }
}
