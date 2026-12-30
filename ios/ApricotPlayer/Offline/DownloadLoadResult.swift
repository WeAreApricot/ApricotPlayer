import Foundation

enum DownloadLoadResult: Equatable, Sendable {
    case records([DownloadRecord])
    /// The list could not be decoded. It was kept under another name and nothing was deleted.
    case setAside
    /// The list exists but cannot be read yet, for example before the first unlock.
    case unreadable
}
