import SwiftUI

struct PodcastDirectoryRow: View {
    let podcast: DirectoryPodcast
    let isSubscribed: Bool
    let open: () -> Void
    let subscribe: () -> Void

    var body: some View {
        Button(action: open) {
            HStack {
                PodcastArtwork(url: podcast.artwork)
                VStack(alignment: .leading) {
                    Text(podcast.title).font(.headline).foregroundStyle(.primary)
                    Text(facts).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                PodcastDisclosure()
            }
        }
        .tint(.primary)
        .swipeActions {
            if !isSubscribed {
                Button("Naroči se", systemImage: "plus", action: subscribe).tint(.green)
            }
        }
        .contextMenu {
            if !isSubscribed { Button("Naroči se", systemImage: "plus", action: subscribe) }
            if let page = podcast.pageURL { ShareLink("Deli podkast", item: page) }
        }
    }

    private var facts: String {
        var parts = isSubscribed ? [String(localized: "Naročeno")] : []
        parts += [podcast.author, podcast.genre].filter { !$0.isEmpty }
        if podcast.episodeCount > 0 { parts.append(PodcastText.episodes(podcast.episodeCount)) }
        return parts.joined(separator: ", ")
    }
}
