import SwiftUI

/// The rows of a `PagedList` inside a `ReturningList`, with a way to get more of them.
struct PagedRows<Item: Identifiable & Sendable, Destination: Hashable, Content: View>: View where Item.ID == String {
    let list: PagedList<Item>
    let navigator: ListNavigator<Destination>
    var emptyText: LocalizedStringKey = "Ni zadetkov"
    @ViewBuilder let content: (PagedList<Item>.Row) -> Content

    var body: some View {
        ForEach(list.rows) { row in
            content(row)
                .frame(minHeight: 44)
                .accessibilityFocused(navigator.focus, equals: row.id)
                .id(row.id)
        }
        LoadStateSection(phase: list.phase, isEmpty: list.rows.isEmpty, emptyText: emptyText) { await focus(list.retry()) }
        if list.next != nil, list.phase == .loaded {
            Button("Naloži več", systemImage: "chevron.down") {
                Task { await focus(list.more()) }
            }
            .disabled(list.isLoadingMore)
        }
    }

    /// VoiceOver continues where the list went on.
    private func focus(_ row: String?) async {
        guard let row else { return }
        await Task.yield()
        navigator.focus.wrappedValue = row
    }
}
