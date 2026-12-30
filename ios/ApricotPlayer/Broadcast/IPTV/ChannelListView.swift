import SwiftUI

struct ChannelListView: View {
    let session: IPTVSession
    let filter: ChannelFilter
    let title: String
    @State private var channels: [IPTVChannel]?

    var body: some View {
        let shown = channels ?? []
        ReturningList(rowIDs: shown.map(\.id)) { navigator in
            ForEach(shown) { channel in
                ChannelRow(channel: channel, source: session.source, programme: session.guide.nowNext(channel.guideID, at: session.now).now) { destination in
                    navigator.open(destination, from: channel.id)
                }
                .accessibilityFocused(navigator.focus, equals: channel.id)
            }
            IPTVStatusSection(session: session, isEmpty: shown.isEmpty, isSorting: channels == nil)
        } screen: { (destination: ChannelDestination) in
            switch destination {
            case .details(let channel): ChannelDetailsView(channel: channel, session: session)
            case .episodes(let series): EpisodesView(series: series, session: session)
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .task(id: session.revision) { await update() }
        .task(keepTime)
    }

    private func update() async {
        let isFirst = channels == nil
        let found = await filter.apply(to: session.channels)
        guard !Task.isCancelled else { return }
        channels = found
        if isFirst, !filter.search.isEmpty { BroadcastAnnouncement.post(String(localized: "Število zadetkov: \(found.count)")) }
    }

    /// Moves to the next programme on time, without touching the rows.
    private func keepTime() async {
        while !Task.isCancelled {
            session.updateTime()
            try? await Task.sleep(for: .seconds(60))
        }
    }
}
