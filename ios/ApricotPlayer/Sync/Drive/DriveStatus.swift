import Foundation

/// Everything the screens show about the connection.
struct DriveStatus: Sendable {
    var state: DriveState
    var isAutomatic: Bool
    var canUndo: Bool

    /// This phone waits until another device approves it.
    var isPending: Bool { state.devices[state.device].map { !$0.approved } ?? false }
    /// The user has not confirmed the first merge yet.
    var needsFirstMerge: Bool { state.last == nil }
    var waiting: [(id: String, device: DriveDevice)] {
        state.devices.filter { !$0.value.approved && $0.key != state.device }.map { ($0.key, $0.value) }
    }
}
