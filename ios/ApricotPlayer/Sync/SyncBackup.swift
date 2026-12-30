import Foundation

/// What both sides had before a sync.
struct SyncBackup: Codable, Sendable {
    var date: Date
    var phone: PhoneData
    var folder: Data?
    var files: [SyncFileChange]
}
