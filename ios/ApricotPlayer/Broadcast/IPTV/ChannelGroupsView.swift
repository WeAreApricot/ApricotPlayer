import SwiftUI

/// Categories of one kind, or its channels when there is nothing to choose.
struct ChannelGroupsView: View {
    let session: IPTVSession
    let kind: ChannelKind
    let title: String
    @State private var groups: [ChannelGroup]?

    var body: some View {
        VStack(spacing: 0) {
            if let groups, groups.isEmpty {
                ChannelListView(session: session, filter: ChannelFilter(kind: kind), title: title)
            } else {
                let shown = groups ?? []
                ReturningList(rowIDs: shown.map(\.rowID)) { navigator in
                    ForEach(shown) { group in
                        ChannelGroupRow(group: group, symbol: "folder") { navigator.open(group, from: group.rowID) }
                            .accessibilityFocused(navigator.focus, equals: group.rowID)
                    }
                    IPTVStatusSection(session: session, isEmpty: shown.isEmpty, isSorting: groups == nil)
                } screen: { (group: ChannelGroup) in
                    ChannelListView(session: session, filter: group.filter, title: group.title)
                        .modifier(IPTVRefreshButton(session: session))
                }
            }
        }
        .navigationTitle(title)
        .task(id: session.revision) { groups = await ChannelGroup.categories(of: kind, in: session.channels) }
    }
}
