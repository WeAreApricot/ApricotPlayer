import Foundation

enum DownloadState: Codable, Equatable, Sendable {
    case downloading
    /// An HLS stream is saved only after the listener confirms the right to keep a copy.
    case awaitingAuthorization
    case cancelled
    case failed(DownloadFailure)
    case completed
}
