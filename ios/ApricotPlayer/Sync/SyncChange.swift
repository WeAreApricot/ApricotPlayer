import Foundation

struct SyncChange: Identifiable, Sendable {
    enum Target: Sendable { case phone, computer }

    let target: Target
    let category: SyncCategory
    let key: String
    let title: String
    let old: SyncValue?
    let new: SyncValue?

    var id: String { "\(target)|\(category.rawValue)|\(key)" }
    var record: SyncKey { SyncKey(category: category, key: key) }
}

struct SyncKey: Hashable, Sendable {
    let category: SyncCategory
    let key: String
}
