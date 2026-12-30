import Foundation

struct Track: Identifiable, Hashable, Codable, Sendable {
    enum Kind: String, Codable, Sendable {
        case file, direct, episode, radio, iptv, audioVault
    }
    var id: String
    var title: String
    var subtitle: String
    var url: URL
    var kind: Kind
    var duration: Double?
    var artwork: URL?

    init(title: String, url: URL, subtitle: String = "", kind: Kind = .direct, id: String? = nil, duration: Double? = nil, artwork: URL? = nil) {
        self.id = id ?? url.absoluteString
        self.title = title
        self.url = url
        self.subtitle = subtitle
        self.kind = kind
        self.duration = duration
        self.artwork = artwork
    }

    var isLive: Bool { kind == .radio || kind == .iptv }
}
