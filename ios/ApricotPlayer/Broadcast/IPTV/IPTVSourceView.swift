import SwiftUI

/// One source: its kinds, or its categories when there is only one kind.
struct IPTVSourceView: View {
    let session: IPTVSession
    @State private var kinds: [ChannelGroup] = []
    @State private var text = ""
    @State private var search = ""
    @State private var errorMessage: String?

    var body: some View {
        @Bindable var session = session
        VStack(spacing: 0) {
            if !search.isEmpty {
                ChannelListView(session: session, filter: ChannelFilter(search: search), title: session.source.name).id(search)
            } else if kinds.count == 1, let kind = kinds.first?.filter.kind {
                ChannelGroupsView(session: session, kind: kind, title: session.source.name)
            } else {
                ReturningList(rowIDs: kinds.map(\.rowID)) { navigator in
                    ForEach(kinds) { group in
                        ChannelGroupRow(group: group, symbol: group.filter.kind?.symbol ?? "tv") { navigator.open(group, from: group.rowID) }
                            .accessibilityFocused(navigator.focus, equals: group.rowID)
                    }
                    IPTVStatusSection(session: session, isEmpty: kinds.isEmpty, isSorting: kinds.isEmpty && !session.channels.isEmpty)
                } screen: { (group: ChannelGroup) in
                    if let kind = group.filter.kind {
                        ChannelGroupsView(session: session, kind: kind, title: group.title)
                            .modifier(IPTVRefreshButton(session: session))
                    }
                }
            }
        }
        .navigationTitle(session.source.name)
        .searchable(text: $text, prompt: "Ime kanala, filma ali serije")
        .autocorrectionDisabled()
        .onSubmit(of: .search) { search = text.trimmed }
        .onChange(of: text) { if text.trimmed.isEmpty { search = "" } }
        .modifier(IPTVRefreshButton(session: session))
        .httpConsentAlert(isPresented: $session.needsHTTPAnswer, answer: answerHTTP)
        .errorAlert($errorMessage)
        .task { await session.open() }
        .task(id: session.revision) { kinds = await ChannelGroup.kinds(in: session.channels) }
    }

    private func answerHTTP(_ isAllowed: Bool) {
        do {
            try IPTVStore.shared.answerHTTP(isAllowed, for: session.source.id)
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
