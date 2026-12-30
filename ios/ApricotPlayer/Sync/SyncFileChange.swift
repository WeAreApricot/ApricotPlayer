import Foundation

/// One file before and after a sync. nil means the file did not exist.
struct SyncFileChange: Codable, Equatable, Sendable {
    let name: String
    let before: Data?
    let after: Data?
}
