import Foundation

/// What the first sync will do, before anything is written.
struct DriveFirstMerge: Identifiable, Sendable {
    let id = UUID()
    let changes: [SyncChange]
    let conflicts: Int
    let skipped: Int
}
