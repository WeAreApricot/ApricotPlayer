import SwiftUI
import UniformTypeIdentifiers

/// Podcast subscriptions. Push it inside the app's navigation stack.
struct PodcastsView: View {
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    private let store: PodcastStore
    @State private var route: PodcastRoute?
    @State private var origin: String?
    @State private var category = ""
    @State private var isAdding = false
    @State private var isImporting = false
    @State private var export: PodcastExportDocument?
    @State private var editing: PodcastFeed?
    @State private var removing: PodcastFeed?
    @State private var failure: String?
    @AccessibilityFocusState private var focus: String?

    init() {
        self.init(store: .shared)
    }

    init(store: PodcastStore) {
        self.store = store
    }

    var body: some View {
        let groups = groups
        List {
            if let message = store.storageMessage {
                PodcastErrorSection(message: message, retry: retryStorage)
            }
            Section("Odkrij") {
                PodcastLinkRow(title: String(localized: "Iskanje podkastov"), systemImage: "magnifyingglass") { open(.search, from: Self.search) }
                    .accessibilityFocused($focus, equals: Self.search)
                    .id(Self.search)
                PodcastLinkRow(title: String(localized: "Priljubljeno po temah"), systemImage: "square.grid.2x2") { open(.genres, from: Self.genres) }
                    .accessibilityFocused($focus, equals: Self.genres)
                    .id(Self.genres)
                PodcastLinkRow(title: String(localized: "Nove epizode"), systemImage: "sparkles", value: newEpisodes) { open(.newEpisodes, from: Self.new) }
                    .accessibilityFocused($focus, equals: Self.new)
                    .id(Self.new)
            }
            ForEach(groups) { group in
                Section(group.title) {
                    ForEach(group.feeds) { feed in
                        PodcastSubscriptionRow(feed: feed, store: store) {
                            open(.feed(feed.id), from: feed.id)
                        } edit: {
                            editing = feed
                        } remove: {
                            removing = feed
                        }
                        .accessibilityFocused($focus, equals: feed.id)
                    }
                }
            }
            if store.isLoaded, store.feeds.isEmpty {
                Section("Naročnine") {
                    Text("Še nimaš naročnin. Poišči podkast, dodaj naslov vira ali uvozi datoteko OPML.")
                    Button("Dodaj z naslovom", systemImage: "link") { isAdding = true }
                    Button("Uvozi naročnine", systemImage: "square.and.arrow.down") { isImporting = true }
                }
            }
        }
        .overlay { if !store.isLoaded { ProgressView("Nalaganje naročnin") } }
        .navigationTitle("Podkasti")
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItem {
                Button("Dodaj z naslovom", systemImage: "plus") { isAdding = true }
            }
            ToolbarItem {
                PodcastsMenu(store: store, category: $category, refresh: refreshFromButton,
                             importFile: { isImporting = true }, exportFile: prepareExport, failure: $failure)
            }
        }
        .modifier(PodcastNavigation(route: $route, focus: $focus, origin: origin, order: focusOrder(groups), store: store))
        .sheet(isPresented: $isAdding) { PodcastAddFeedView(store: store) }
        .sheet(item: $editing) { PodcastFeedSettingsView(feed: $0, store: store) }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: PodcastExportDocument.readableContentTypes + [.plainText],
                      onCompletion: importFile)
        .fileExporter(isPresented: $export.hasPodcastValue, document: export, contentType: export?.contentType ?? .xml,
                      defaultFilename: export?.format.fileName, onCompletion: finishExport)
        .alert("Prenehaj spremljati?", isPresented: $removing.hasPodcastValue, presenting: removing) { feed in
            Button("Prenehaj spremljati", role: .destructive) { remove(feed) }
            Button("Prekliči", role: .cancel) { }
        } message: { feed in
            Text("\(feed.title). Prenesene datoteke in položaji predvajanja ostanejo.")
        }
        .alert("Dejanje ni uspelo", isPresented: $failure.hasPodcastValue) { } message: { Text(failure ?? "") }
        .task { await prepare() }
        .onChange(of: store.library.pendingDownloads, initial: true, startDownloads)
    }

    private static let search = "podcasts-search"
    private static let genres = "podcasts-genres"
    private static let new = "podcasts-new"

    private var groups: [PodcastFeedGroup] {
        PodcastFeedGroup.groups(store.feeds, category: store.categories.contains(category) ? category : "")
    }

    private var newEpisodes: String {
        let count = store.feeds.reduce(0) { $0 + $1.episodes.count(where: \.isNew) }
        return count == 0 ? "" : PodcastText.newEpisodes(count)
    }

    private func focusOrder(_ groups: [PodcastFeedGroup]) -> [String] {
        [Self.search, Self.genres, Self.new] + groups.flatMap { $0.feeds.map(\.id) }
    }

    private func open(_ destination: PodcastRoute, from row: String) {
        origin = row
        route = destination
    }

    private func prepare() async {
        await store.load()
        store.markFinished(positions: library.positions)
        // Leaving the screen does not interrupt the quiet refresh.
        await Task { await store.refreshIfStale() }.value
    }

    private func startDownloads() {
        for track in store.takePendingDownloads() { downloads.start(track) }
    }

    private func refresh() async {
        let summary = await Task { await store.refreshAll() }.value
        PodcastSpeech.announce(summary.message)
    }

    private func refreshFromButton() {
        Task { await refresh() }
    }

    private func retryStorage() {
        Task { await store.retryStorage() }
    }

    private func remove(_ feed: PodcastFeed) {
        let position = PodcastFocusReturn(origin: feed.id, order: focusOrder(groups))
        store.unsubscribe(feed.id)
        PodcastSpeech.announce(String(localized: "Naročnina odstranjena"))
        focus = position.target(in: focusOrder(groups))
    }

    private func importFile(_ result: Result<URL, any Error>) {
        Task {
            do {
                let data = try await PodcastExchange.read(try result.get())
                let summary = try await store.importSubscriptions(data)
                PodcastSpeech.announce(summary.message)
                await store.refreshIfStale()
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func prepareExport(_ format: PodcastExchangeFormat) {
        Task {
            do {
                export = PodcastExportDocument(data: try await store.exportSubscriptions(format), format: format)
            } catch {
                failure = error.localizedDescription
            }
        }
    }

    private func finishExport(_ result: Result<URL, any Error>) {
        switch result {
        case .success: PodcastSpeech.announce(String(localized: "Naročnine so izvožene"))
        case .failure(let error): failure = error.localizedDescription
        }
    }
}
