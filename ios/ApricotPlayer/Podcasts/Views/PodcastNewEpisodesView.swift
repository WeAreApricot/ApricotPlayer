import SwiftUI

struct PodcastNewEpisodesView: View {
    let store: PodcastStore
    @State private var route: PodcastRoute?
    @State private var origin: String?
    @AccessibilityFocusState private var focus: String?

    var body: some View {
        let contexts = contexts
        List {
            PodcastEpisodeList(contexts: contexts, showsFeed: true, store: store, focus: $focus, open: open)
        }
        .overlay {
            if contexts.isEmpty {
                ContentUnavailableView("Ni novih epizod", systemImage: "checkmark.circle",
                                       description: Text("Nove epizode naročenih podkastov se pokažejo tukaj po osvežitvi."))
            }
        }
        .navigationTitle("Nove epizode")
        .refreshable { await refresh() }
        .toolbar {
            Button("Počisti seznam novih", systemImage: "checkmark.circle", action: clear)
                .disabled(contexts.isEmpty)
        }
        .modifier(PodcastNavigation(route: $route, focus: $focus, origin: origin, order: contexts.map(\.id), store: store))
    }

    private var contexts: [PodcastEpisodeContext] {
        store.feeds.flatMap { feed in
            feed.episodes.filter(\.isNew).map { PodcastEpisodeContext($0, feed: feed) }
        }.sorted { ($0.episode.published ?? .distantPast) > ($1.episode.published ?? .distantPast) }
    }

    private func open(_ context: PodcastEpisodeContext) {
        origin = context.id
        route = .episode(context)
    }

    private func refresh() async {
        let summary = await Task { await store.refreshAll() }.value
        PodcastSpeech.announce(summary.message)
    }

    private func clear() {
        store.clearNew()
        PodcastSpeech.announce(String(localized: "Seznam novih epizod je počiščen"))
    }
}
