import SwiftUI

struct PodcastFeedView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    let feedID: String
    let store: PodcastStore
    @State private var route: PodcastRoute?
    @State private var origin: String?
    @State private var query = ""
    @State private var filter = PodcastEpisodeFilter.all
    @State private var kept = KeptRows<ShownKey>()
    @State private var isEditing = false
    @State private var isConfirmingRemoval = false
    @AccessibilityFocusState private var focus: String?

    var body: some View {
        let feed = store.feed(feedID)
        let contexts = contexts(of: feed)
        List {
            if let feed {
                PodcastFeedHeader(title: feed.title, author: feed.author, summary: feed.summary, category: feed.category)
                if !feed.lastError.isEmpty {
                    PodcastErrorSection(message: feed.lastError, retry: refreshFromButton)
                }
                Section {
                    PodcastEpisodeList(contexts: contexts, store: store, focus: $focus, open: open)
                } header: {
                    Text(PodcastText.episodes(contexts.count))
                }
            }
        }
        .overlay {
            if feed == nil {
                ContentUnavailableView("Podkast ni več med naročninami", systemImage: "mic.slash")
            } else if contexts.isEmpty, !query.isEmpty {
                ContentUnavailableView.search
            } else if contexts.isEmpty, filter != .all {
                ContentUnavailableView {
                    Label("Ni takih epizod", systemImage: "mic")
                } actions: {
                    Button("Pokaži vse epizode") { filter = .all }
                }
            }
        }
        .navigationTitle(feed?.title ?? String(localized: "Podkast"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Išči med epizodami")
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem { PodcastDisplayMenu(filter: $filter, order: order).disabled(feed == nil) }
            ToolbarItem {
                Menu("Možnosti podkasta", systemImage: "ellipsis") {
                    Button("Osveži", systemImage: "arrow.clockwise", action: refreshFromButton)
                    if (feed?.unplayedCount ?? 0) > 0 {
                        Button("Označi vse kot poslušano", systemImage: "checkmark.circle") { markAll(played: true) }
                    } else {
                        Button("Označi vse kot neposlušano", systemImage: "circle") { markAll(played: false) }
                    }
                    Button("Uredi naročnino", systemImage: "slider.horizontal.3") { isEditing = true }
                    if let url = feed?.siteURL ?? feed?.url {
                        ShareLink("Deli podkast", item: url)
                    }
                    Button("Prenehaj spremljati", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                }
                .disabled(feed == nil)
            }
        }
        .modifier(PodcastNavigation(route: $route, focus: $focus, origin: origin, order: contexts.map(\.id), store: store))
        .sheet(isPresented: $isEditing) {
            if let feed { PodcastFeedSettingsView(feed: feed, store: store) }
        }
        .alert("Prenehaj spremljati ta podkast?", isPresented: $isConfirmingRemoval) {
            Button("Prenehaj spremljati", role: .destructive, action: unsubscribe)
            Button("Prekliči", role: .cancel) { }
        } message: {
            Text("Prenesene datoteke in položaji predvajanja ostanejo.")
        }
        .onChange(of: contexts.map(\.id), initial: true) { _, ids in kept.show(ids, for: ShownKey(filter: filter, query: query)) }
        .task { store.markFinished(positions: library.positions) }
    }

    private struct ShownKey: Hashable {
        var filter: PodcastEpisodeFilter
        var query: String
    }

    private var order: Binding<PodcastEpisodeOrder> {
        // The choice belongs to the podcast and is saved with it.
        Binding { store.feed(feedID)?.order ?? .newest } set: { value in store.configure(feedID) { $0.order = value } }
    }

    private func contexts(of feed: PodcastFeed?) -> [PodcastEpisodeContext] {
        guard let feed else { return [] }
        let downloaded = filter == .downloaded ? Set(downloads.items.map(\.id)) : []
        let started = filter == .inProgress ? Set(library.positions.filter { $0.value > 0 }.keys) : []
        let episodes = filter.apply(to: feed.episodes, downloaded: downloaded, started: started, query: query,
                                    kept: kept.ids(for: ShownKey(filter: filter, query: query)))
        return feed.order.apply(to: episodes)
            .map { PodcastEpisodeContext($0, feed: feed) }
    }

    private func open(_ context: PodcastEpisodeContext) {
        origin = context.id
        route = .episode(context)
    }

    private func refresh() async {
        // A separate task survives the view update that a refresh itself causes.
        let summary = await Task { await store.refresh([feedID]) }.value
        PodcastSpeech.announce(summary.message)
    }

    private func refreshFromButton() {
        Task { await refresh() }
    }

    private func markAll(played: Bool) {
        store.setAllPlayed(played, feedID: feedID, positions: library.positions)
        PodcastSpeech.announce(played ? String(localized: "Vse epizode so označene kot poslušane")
            : String(localized: "Vse epizode so označene kot neposlušane"))
    }

    private func unsubscribe() {
        store.unsubscribe(feedID)
        dismiss()
    }
}
