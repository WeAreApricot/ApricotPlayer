import SwiftUI

/// What is on now, what follows and the rest of the guide.
struct ChannelDetailsView: View {
    let channel: IPTVChannel
    let session: IPTVSession

    var body: some View {
        let programmes = session.guide.upcoming(channel.guideID, after: session.now)
        let current = session.guide.nowNext(channel.guideID, at: session.now).now
        List {
            Section {
                if channel.kind != .series {
                    if channel.needsPreparation(in: session.source) {
                        PreparedChannelRow(track: channel.track(in: session.source))
                    } else {
                        TrackRow(track: channel.track(in: session.source))
                    }
                }
                if !channel.group.isEmpty { LabeledContent("Kategorija", value: channel.group) }
                if !channel.number.isEmpty { LabeledContent("Številka kanala", value: channel.number) }
            }
            if let current {
                Section("Zdaj") { ProgrammeRow(programme: current) }
            }
            let following = programmes.filter { $0.start > session.now }
            if !following.isEmpty {
                Section("Sledi") { ForEach(following) { ProgrammeRow(programme: $0) } }
            }
            if programmes.isEmpty {
                Text("Za ta kanal ni podatkov o oddajah.")
            }
        }
        .navigationTitle(IPTVChannel.shown(channel.name))
        .navigationBarTitleDisplayMode(.inline)
    }
}
