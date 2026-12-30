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
    /// iOS plays live channels as HLS; a provider may offer only MPEG-TS.
    var prefersHLS = true

    /// The guide of an Xtream provider is at a known address.
    func guideURL(kind: IPTVSourceKind) -> URL? {
        if !guideAddress.trimmed.isEmpty { return URL.web(guideAddress) }
        guard kind == .xtream, usesProviderGuide, let base = XtreamAddress(self) else { return nil }
        return base.guide
    }
}
