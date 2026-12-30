import SwiftUI

/// What rows of a `ReturningList` use to open screens and keep their focus.
/// The place is remembered at once, before the action can change the list.
@MainActor
struct ListNavigator<Destination: Hashable> {
    let rowIDs: [String]
    let focus: AccessibilityFocusState<String?>.Binding
    @Binding var memory: RowFocus
    @Binding var pushed: ScreenRoute<Destination>?
    @Binding var sheet: ScreenRoute<Destination>?
    @Binding var removed: String?

    func open(_ destination: Destination, from row: String) {
        memory.leave(from: row, rows: rowIDs)
        pushed = ScreenRoute(destination: destination, origin: row)
    }

    func present(_ destination: Destination, from row: String) {
        memory.leave(from: row, rows: rowIDs)
        sheet = ScreenRoute(destination: destination, origin: row)
    }

    /// Call before an action that takes the row off the list.
    func willRemove(_ row: String) {
        memory.leave(from: row, rows: rowIDs)
        removed = row
    }
}
