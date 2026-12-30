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
    /// Read from the file when it is imported.
    var tags: MediaTags?
    /// The part of the file this track plays, for a track of a CUE sheet.
    var segment: MediaSegment?
    /// The listener's own folder in the library. The file itself never moves.
    var folder: String?

    init(title: String, url: URL, subtitle: String = "", kind: Kind = .direct, id: String? = nil, duration: Double? = nil, artwork: URL? = nil) {
        self.id = id ?? url.absoluteString
        self.title = title
        self.url = url
        self.subtitle = subtitle
        self.kind = kind
        self.duration = duration
        self.artwork = artwork
    }

    /// Keep the publisher's URL as the desktop sync key. Only the request is upgraded to HTTPS,
    /// unless the server is known to offer nothing but HTTP.
    var requestURL: URL {
        switch kind {
        case .episode, .radio, .direct: TransportMemory.shared.preferred(url)
        case .file, .iptv, .audioVault: url
        }
    }

    /// `artwork` that stays valid when an app update moves the container.
    var cover: URL? { artwork.map(CoverStore.current) }

    var isAudiobook: Bool { kind == .file && url.pathExtension.lowercased() == "m4b" }

    /// Films and episodes of an IPTV source have a length and a position.
    var isLive: Bool { kind == .radio || (kind == .iptv && !BroadcastReference.isOnDemand(url)) }
}
