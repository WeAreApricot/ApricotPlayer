import Foundation

/// An entry with its place in the whole playlist, also while a search hides others.
struct PlaylistRow: Identifiable, Hashable, Sendable {
    let index: Int
    let entry: PlaylistEntry

    var id: UUID { entry.id }
}
