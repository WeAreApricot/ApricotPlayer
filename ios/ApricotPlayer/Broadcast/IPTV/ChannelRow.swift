import SwiftUI

struct ChannelRow: View {
    let channel: IPTVChannel
    let source: IPTVSource
    let programme: Programme?
    let open: (ChannelDestination) -> Void

    var body: some View {
        VStack(alignment: .leading) {
            if channel.kind == .series {
                OpenRow(title: IPTVChannel.shown(channel.name), symbol: channel.kind.symbol, detail: channel.group) { open(.episodes(channel)) }
            } else if channel.needsPreparation(in: source) {
                PreparedChannelRow(track: channel.track(in: source)).accessibilityValue(nowText)
            } else {
                // The programme is a value, not a part of the track: a saved
                // channel must not keep yesterday's programme.
                TrackRow(track: channel.track(in: source)).accessibilityValue(nowText)
            }
            if programme != nil {
                Text(nowText).font(.subheadline).foregroundStyle(.secondary).accessibilityHidden(true)
            }
        }
        .swipeActions(edge: .leading, allowsFullSwipe: false) {
            Button("Podrobnosti oddaje", systemImage: "info.circle") { open(.details(channel)) }.tint(.blue)
        }
    }

    private var nowText: String {
        programme.map { String(localized: "Zdaj: \($0.title)") } ?? ""
    }
}
