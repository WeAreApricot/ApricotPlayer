import Foundation

/// One occurrence of a track in a playlist. The same track may appear several
/// times, so identity never comes from the track.
struct PlaylistEntry: Identifiable, Hashable, Sendable {
    let id: UUID
    var track: Track

    init(id: UUID = UUID(), track: Track) {
        self.id = id
        self.track = track
    }
}
