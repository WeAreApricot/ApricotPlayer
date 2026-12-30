import SwiftUI

/// Episodes of a podcast before subscribing. Nothing is saved until the user subscribes.
struct PodcastPreviewView: View {
    let podcast: DirectoryPodcast
    let store: PodcastStore
    @State private var removedFeed: PodcastFeed?
    @State private var document: PodcastFeedDocument?
    @State private var errorMessage: String?
    @State private var attempt = 0
    @State private var failure: String?
    @State private var route: PodcastRoute?
    @State private var origin: String?
    @AccessibilityFocusState private var focus: String?

    var body: some View {
        let feed = store.feed(podcast.id)
        let contexts = contexts(feed: feed)
        List {
            PodcastFeedHeader(title: podcast.title, author: podcast.author, summary: document?.summary ?? "")
            Section {
                // The same button stays in place, so focus does not jump after subscribing.
                Button(feed == nil ? "Naroči se" : "Naročeno", systemImage: feed == nil ? "plus" : "checkmark", action: toggleSubscription)
                    .disabled(feed == nil && document == nil && removedFeed == nil)
                    .accessibilityHint(feed == nil ? Text("") : Text("Prenehaj spremljati"))
            }
            if let errorMessage {
                PodcastErrorSection(message: errorMessage) { attempt += 1 }
            } else if document == nil {
                ProgressView("Nalaganje epizod")
            } else {
                Section {
                    PodcastEpisodeList(contexts: contexts, store: store, focus: $focus, open: open)
                } header: {
                    Text(PodcastText.episodes(contexts.count))
                }
            }
        }
        .navigationTitle("Podkast")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let page = podcast.pageURL { ShareLink("Deli podkast", item: page) }
        }
        .modifier(PodcastNavigation(route: $route, focus: $focus, origin: origin, order: contexts.map(\.id), store: store))
        .task(id: attempt) { await load() }
        .alert("Naročnina ni uspela", isPresented: $failure.hasPodcastValue) { } message: { Text(failure ?? "") }
    }

    private func contexts(feed: PodcastFeed?) -> [PodcastEpisodeContext] {
        if let feed { return feed.episodes.map { PodcastEpisodeContext($0, feed: feed) } }
        return PodcastFeed.newestFirst(document?.episodes ?? []).map { PodcastEpisodeContext($0, podcast: podcast) }
    }

    private func load() async {
        guard document == nil else { return }
        errorMessage = nil
        await store.load()
        do {
            if case .document(let result) = try await store.service.fetchFeed(podcast.feedURL, etag: nil, lastModified: nil, login: nil) {
                document = result
            }
        } catch {
            if !Task.isCancelled { errorMessage = PodcastError(error).localizedDescription }
        }
    }

    private func open(_ context: PodcastEpisodeContext) {
        origin = context.id
        route = .episode(context)
    }

    private func toggleSubscription() {
        if let feed = store.feed(podcast.id) {
            if feed.hasLogin != true { removedFeed = feed }
            store.unsubscribe(feed.id)
            PodcastSpeech.announce(String(localized: "Naročnina odstranjena"))
            return
        }
        do {
            if let removedFeed {
                try store.resubscribe(removedFeed)
                self.removedFeed = nil
            } else if let document {
                try store.subscribe(to: document, at: podcast.feedURL)
            } else { return }
            PodcastSpeech.announce(String(localized: "Naročeno: \(podcast.title)"))
        } catch {
            failure = error.localizedDescription
        }
    }
}
