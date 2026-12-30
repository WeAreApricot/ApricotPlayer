import Foundation

/// An address to play and what is allowed with it. It may hold a login, so it
/// is never saved, shown or logged.
struct StreamRequest: Equatable, Sendable {
    var url: URL
    var rule = TransportRule.open
    var userAgent: String?
    /// The identity of a portal, only for its own server.
    var cookie: String?
    /// A television channel: its provider may offer HLS beside MPEG-TS, and its
    /// address is opened as the source gives it.
    var isChannel = false
    /// The public HTTP address that `url` replaced with HTTPS.
    var listed: URL?
}

extension StreamRequest {
    /// The same request elsewhere. The identity of a portal stays with its server.
    func moved(to url: URL) -> StreamRequest {
        var next = self
        next.url = url
        if !url.hasSameOrigin(as: self.url) { next.cookie = nil }
        return next
    }

    @MainActor
    init(_ track: Track) throws {
        if IPTVResolver.handles(track) {
            self = try IPTVResolver.request(track)
            return
        }
        // A link has no place to keep a consent. Stations and IPTV sources do.
        if track.kind == .direct, !track.url.isSecure, track.url.holdsCredentials { throw StreamError.needsPrivateSource }
        self.init(url: track.url, rule: track.kind == .audioVault ? .fixed : .open)
    }
}
