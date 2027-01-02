import SwiftUI

/// A list that gives VoiceOver focus back to the row a screen was opened from,
/// or to its nearest surviving neighbour. When the system has already returned
/// the focus, or the list only refreshes, the focus is left alone.
struct ReturningList<Destination: Hashable, Rows: View, Screen: View>: View {
    let rowIDs: [String]
    @ViewBuilder let rows: (ListNavigator<Destination>) -> Rows
    @ViewBuilder let screen: (Destination) -> Screen

    @State private var pushed: ScreenRoute<Destination>?
    @State private var sheet: ScreenRoute<Destination>?
    @State private var removed: String?
    @State private var memory = RowFocus()
    @AccessibilityFocusState private var focused: String?

    var body: some View {
        ScrollViewReader { proxy in
            List {
                rows(ListNavigator(
                    rowIDs: rowIDs, focus: $focused, memory: $memory, pushed: $pushed, sheet: $sheet, removed: $removed,
                    scroll: { proxy.scrollTo($0) }
                ))
            }
            .navigationDestination(item: $pushed) { route in
                screen(route.destination)
                    // The end of the way back; a cancelled gesture does not get here.
                    .onDisappear { if pushed == nil { giveBack(proxy) } }
            }
            .sheet(item: $sheet, onDismiss: { giveBack(proxy) }) { route in
                screen(route.destination)
            }
            .onChange(of: rowIDs) { _, ids in
                guard let removed, !ids.contains(removed) else { return }
                if focused == removed { focused = nil }
                self.removed = nil
                giveBack(proxy)
            }
        }
    }

    private func giveBack(_ proxy: ScrollViewProxy) {
        guard let row = memory.comeBack(rows: rowIDs), focused == nil else { return }
        proxy.scrollTo(row)
        focused = row
    }
}
