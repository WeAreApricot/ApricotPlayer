import Foundation

/// One occurrence of a track in the queue. The same track may appear several times, so identity never comes from the track.
struct QueueEntry: Identifiable, Hashable, Codable, Sendable {
    let id: UUID
    let track: Track
    /// Entries the listener added by hand survive when other content starts playing.
    let isManual: Bool

    init(id: UUID = UUID(), track: Track, isManual: Bool = false) {
        self.id = id
        self.track = track
        self.isManual = isManual
    }
}
