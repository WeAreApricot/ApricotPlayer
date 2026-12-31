import Foundation

/// One item of a source. `link` may hold a login and is only kept encrypted.
struct IPTVChannel: Codable, Equatable, Hashable, Identifiable, Sendable {
    /// Lasting within the source; it does not depend on the row.
    var id: String
    var name: String
    var group = ""
    var number = ""
    var guideID = ""
    /// A stream address, a portal command, or empty for Xtream.
    var link = ""
    var kind = ChannelKind.live
    /// The provider's own number, for Xtream.
    var providerID = ""
    var fileExtension = ""

    /// The item for the player and the library, without any private data.
    /// Artwork is left out, because its address names the provider.
    func track(in source: IPTVSource) -> Track {
        let reference: BroadcastReference = source.kind == .xtream
            ? .provider(source: source.id, kind: kind, id: providerID, fileExtension: fileExtension)
            : .item(source: source.id, digest: BroadcastReference.digest(id))
        return Track(
            title: Self.shown(name), url: reference.url, subtitle: group.contains("://") ? "" : group,
            kind: .iptv, id: "iptv:\(source.id)/\(BroadcastReference.digest(id))")
    }

    /// A name that is an address could show a login.
    static func shown(_ name: String) -> String {
        name.trimmed.isEmpty || name.contains("://") ? String(localized: "Kanal brez imena") : name.trimmed
    }

    /// Portals make a link just before playing, and streams of other kinds
    /// than HTTP get a clear message instead of a failed player.
    func needsPreparation(in source: IPTVSource) -> Bool {
        switch source.kind {
        case .xtream: false
        case .stalker: true
        case .playlist: PlaylistLink(link)?.url.isWebAddress != true
        }
    }
}
