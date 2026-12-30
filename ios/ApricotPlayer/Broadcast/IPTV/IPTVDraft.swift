import Foundation

/// The form of a source.
struct IPTVDraft: Equatable {
    var name = ""
    var kind = IPTVSourceKind.playlist
    var secret = IPTVSecret()
    /// Names of files chosen now, for showing.
    var playlistFile = ""
    var guideFile = ""

    /// Values ready to save, without what another kind of source uses.
    func checked() throws -> (name: String, kind: IPTVSourceKind, secret: IPTVSecret) {
        var clean = secret
        clean.address = secret.address.trimmed
        clean.guideAddress = secret.guideBookmark == nil ? secret.guideAddress.trimmed : ""
        clean.username = secret.username.trimmed
        clean.mac = secret.mac.trimmed.uppercased().replacing("-", with: ":")
        if kind != .playlist { clean.playlistBookmark = nil }
        if clean.playlistBookmark != nil { clean.address = "" }
        if kind != .xtream { (clean.username, clean.password) = ("", "") }
        if kind != .stalker { clean.mac = "" }
        guard !name.trimmed.isEmpty, clean.playlistBookmark != nil || !clean.address.isEmpty else { throw IPTVError.incomplete }
        guard clean.playlistBookmark != nil || URL.web(clean.address) != nil else { throw IPTVError.needsWebAddress }
        guard clean.guideAddress.isEmpty || URL.web(clean.guideAddress) != nil else { throw IPTVError.needsWebAddress }
        guard kind != .stalker || StalkerPortal.isValidMAC(clean.mac) else { throw IPTVError.invalidMAC }
        guard !clean.needsHTTPAnswer else { throw StreamError.insecure }
        return (name.trimmed, kind, clean)
    }
}
