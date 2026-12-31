import Foundation

/// Decides what may be downloaded before any request is made.
enum DownloadPolicy {
    /// Streaming services that do not permit saving their content outside their own apps.
    private static let excludedDomains = [
        "youtube.com", "youtu.be", "youtube-nocookie.com", "googlevideo.com",
        "spotify.com", "spotify.link", "scdn.co", "spotifycdn.com"
    ]

    static func medium(for track: Track) throws(DownloadFailure) -> DownloadMedium {
        switch track.kind {
        case .radio, .iptv: throw .liveStream
        case .file: throw .alreadyLocal
        case .audioVault: throw .unsupportedSource
        case .direct, .episode: break
        }
        if track.url.isFileURL { throw .alreadyLocal }
        guard permits(track.requestURL) else { throw .unsupportedSource }
        return track.url.pathExtension.lowercased() == "m3u8" ? .hls : .file
    }

    static func permits(_ url: URL) -> Bool {
        // HTTP only from a public server that is known to offer nothing better.
        guard url.isSecure || (url.isWebAddress && !url.holdsCredentials && TransportMemory.shared.connection(to: url) == .plain),
              let host = url.host()?.lowercased(), host.isEmpty == false else { return false }
        return excludedDomains.contains { host == $0 || host.hasSuffix(".\($0)") } == false
    }
}
