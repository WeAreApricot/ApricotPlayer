import Foundation

struct SyncState: Codable, Sendable {
    struct Pair: Codable, Sendable {
        var generation: UUID
        var base: SyncRecords
    }

    var version = 1
    /// Security-scoped bookmark of the chosen folder.
    var folder: Data?
    var folderName: String?
    var lastSync: Date?
    var pairs: [UUID: Pair] = [:]
    /// Optional, because files of earlier versions do not have it.
    var episodes: EpisodeMemory?

    /// The last shared state, only if the folder still is the copy written then.
    func base(for marker: SyncFolder.Marker?) -> SyncRecords? {
        guard let marker, let pair = pairs[marker.pair], pair.generation == marker.generation else { return nil }
        return pair.base
    }
}
