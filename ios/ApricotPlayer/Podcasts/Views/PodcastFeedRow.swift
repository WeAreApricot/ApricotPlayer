import SwiftUI

struct PodcastFeedRow: View {
    @Environment(\.locale) private var locale
    let feed: PodcastFeed
    let isRefreshing: Bool
    let open: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                PodcastArtwork(url: feed.artwork)
                VStack(alignment: .leading) {
                    Text(feed.title).font(.headline).foregroundStyle(.primary)
                    Text(facts).font(.subheadline).foregroundStyle(.secondary)
                    if !feed.lastError.isEmpty {
                        Label("Osvežitev ni uspela", systemImage: "exclamationmark.triangle")
                            .font(.subheadline)
                    }
                }
                Spacer()
                if isRefreshing { ProgressView().accessibilityHidden(true) }
                PodcastDisclosure()
            }
        }
        .tint(.primary)
    }

    private var facts: String {
        if feed.episodes.isEmpty { return String(localized: "Epizode še niso prenesene") }
        var parts = [PodcastText.unplayed(feed.unplayedCount)]
        if let date = feed.episodes.first?.published {
            parts.append(String(localized: "zadnja \(PodcastText.date(date, locale: locale))"))
        }
        return parts.joined(separator: ", ")
    }
}
