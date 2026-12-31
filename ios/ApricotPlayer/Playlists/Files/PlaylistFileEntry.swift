import Foundation

/// An entry as the file names it, before its address is known to be playable.
struct PlaylistFileEntry: Equatable, Sendable {
    /// A web address or a file name.
    var location: String
    var title = ""
    var subtitle = ""
    var duration: Double?
    /// The formats based on XML and web links write file names percent-encoded.
    var isReference = false
    var kind: Track.Kind?
    var id: String?
    var artwork: URL?

    /// What to call the entry when it cannot be added. The address stays out,
    /// because it may hold a login.
    var label: String {
        if !title.isEmpty { return title }
        if location.contains("://") { return URL(string: location)?.host() ?? String(localized: "Povezava brez imena") }
        return location.split(whereSeparator: { $0 == "/" || $0 == "\\" }).last.map(String.init) ?? String(localized: "Vnos brez imena")
    }
}
