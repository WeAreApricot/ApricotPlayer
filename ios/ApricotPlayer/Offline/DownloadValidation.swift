import Foundation

enum DownloadValidation: Equatable, Sendable {
    case playable(byteCount: Int64)
    /// The address had no HLS suffix, but the server returned an HLS playlist.
    case hlsPlaylist
    case invalid
}
