import Foundation

typealias SyncRecords = [SyncCategory: [String: SyncValue]]

/// What one side has. A missing category is unknown, not empty.
struct SyncSnapshot: Sendable {
    var records: SyncRecords = [:]
    /// Keys in the order of the source list.
    var order: [SyncCategory: [String]] = [:]
    var tracks: [String: Track] = [:]
    var bookmarkTitles: [String: String] = [:]
    /// Playlists that also hold entries only this side can use.
    var mixedPlaylists: Set<String> = []
    var skipped = 0

    mutating func insert(_ value: SyncValue, for key: String, in category: SyncCategory) {
        guard records[category]?[key] == nil else { return }
        records[category, default: [:]][key] = value
        order[category, default: []].append(key)
    }

    mutating func remember(_ track: Track, at address: String) {
        if tracks[address] == nil { tracks[address] = track }
    }
}
