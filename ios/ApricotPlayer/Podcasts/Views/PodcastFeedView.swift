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
            }
        }
        .navigationTitle(feed?.title ?? String(localized: "Podkast"))
        .navigationBarTitleDisplayMode(.inline)
        .searchable(text: $query, prompt: "Išči med epizodami")
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem {
                Menu("Možnosti podkasta", systemImage: "ellipsis") {
                    Picker("Prikaži", selection: $filter) {
                        ForEach(PodcastEpisodeFilter.allCases) { Text($0.name).tag($0) }
                    }
                    Button("Osveži", systemImage: "arrow.clockwise", action: refreshFromButton)
                    Button("Označi vse kot poslušano", systemImage: "checkmark.circle", action: markAllPlayed)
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
        .task { store.markFinished(positions: library.positions) }
    }

    private func contexts(of feed: PodcastFeed?) -> [PodcastEpisodeContext] {
        guard let feed else { return [] }
        let downloaded = filter == .downloaded ? Set(downloads.items.map(\.id)) : []
        return filter.apply(to: feed.episodes, downloaded: downloaded, query: query)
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

    private func markAllPlayed() {
        store.markAllPlayed(feedID)
        PodcastSpeech.announce(String(localized: "Vse epizode so označene kot poslušane"))
    }

    private func unsubscribe() {
        store.unsubscribe(feedID)
        dismiss()
    }
}
