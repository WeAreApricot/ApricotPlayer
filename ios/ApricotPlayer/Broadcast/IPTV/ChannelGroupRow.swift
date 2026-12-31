import SwiftUI

struct ChannelGroupRow: View {
    let group: ChannelGroup
    let symbol: String
    let open: () -> Void

    var body: some View {
        OpenRow(title: group.title, symbol: symbol, detail: String(localized: "Število vnosov: \(group.count)"), action: open)
    }
}
