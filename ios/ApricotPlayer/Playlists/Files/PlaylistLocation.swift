import Foundation

/// The address of a track as another device or program may see it.
enum PlaylistLocation {
    /// A web address without a login, or the path inside this app's Documents.
    /// `nil` for private channels and stations, which stay on the device.
    static func shared(_ track: Track) -> String? {
        guard track.kind != .iptv, track.kind != .audioVault, SyncAddress.isShareable(name: track.title) else { return nil }
        if track.url.isFileURL { return documentsPath(track.url) ?? track.url.lastPathComponent }
        guard SyncAddress.portable(track.url.absoluteString) != nil else { return nil }
        return track.url.absoluteString
    }

    static func isPublicWeb(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme),
              let host = url.host(), !host.isEmpty else { return false }
        return url.user() == nil && url.password() == nil
    }

    /// The path after Documents. The folder before it changes with every
    /// installation, so it says nothing.
    static func documentsPath(_ url: URL) -> String? {
        let parts = url.standardizedFileURL.pathComponents
        guard let index = parts.firstIndex(of: "Documents"), index + 1 < parts.count else { return nil }
        return parts[(index + 1)...].joined(separator: "/")
    }
}
