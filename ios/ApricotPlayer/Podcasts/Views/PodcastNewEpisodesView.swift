import SwiftUI

struct PodcastNewEpisodesView: View {
    let store: PodcastStore
    @State private var kept = KeptRows<Bool>()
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
        .onChange(of: contexts.map(\.id), initial: true) { _, ids in kept.show(ids, for: true) }
        .modifier(PodcastNavigation(route: $route, focus: $focus, origin: origin, order: contexts.map(\.id), store: store))
    }

    private var contexts: [PodcastEpisodeContext] {
        // An opened episode is no longer new, but its row waits for the listener to come back.
        store.contexts(of: kept.ids(for: true).union(store.newEpisodes.map(\.id)))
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
        kept.forget()
        PodcastSpeech.announce(String(localized: "Seznam novih epizod je počiščen"))
    }
}
