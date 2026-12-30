import SwiftUI

struct PodcastDisplayMenu: View {
    @Binding var filter: PodcastEpisodeFilter
    @Binding var order: PodcastEpisodeOrder

    var body: some View {
        Menu("Prikaz epizod", systemImage: "line.3.horizontal.decrease") {
            Picker("Prikaži", selection: $filter) {
                ForEach(PodcastEpisodeFilter.allCases) { Text($0.name).tag($0) }
            }
            Picker("Vrstni red", selection: $order) {
                ForEach(PodcastEpisodeOrder.allCases) { Text($0.name).tag($0) }
            }
        }
        .accessibilityValue(Text("\(filter.name), \(String(localized: order.name))"))
    }
}
