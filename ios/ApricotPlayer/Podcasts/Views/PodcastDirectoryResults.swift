import SwiftUI

/// Results of a directory search or a genre, with loading and error states.
struct PodcastDirectoryResults: View {
    @Environment(\.locale) private var locale
    let request: PodcastDirectoryModel.Request?
    let store: PodcastStore
    @State private var model = PodcastDirectoryModel()
    @State private var attempt = 0
    @State private var route: PodcastRoute?
    @State private var origin: String?
    @State private var failure: String?
    @AccessibilityFocusState private var focus: String?

    var body: some View {
        let subscribed = Set(store.feeds.map(\.id))
        List {
            if let message = model.errorMessage {
                PodcastErrorSection(message: message) { attempt += 1 }
            }
            if !model.podcasts.isEmpty {
                Section("Podkasti") {
                    ForEach(model.podcasts) { podcast in
                        let isSubscribed = subscribed.contains(podcast.id)
                        PodcastDirectoryRow(podcast: podcast, isSubscribed: isSubscribed) {
                            open(podcast, isSubscribed: isSubscribed)
                        } subscribe: {
                            subscribe(to: podcast)
                        }
                        .accessibilityFocused($focus, equals: podcast.id)
                    }
                }
            }
        }
        .overlay { overlay }
        .modifier(PodcastNavigation(route: $route, focus: $focus, origin: origin, order: model.podcasts.map(\.id), store: store))
        .task(id: Load(request: request, attempt: attempt)) { await load() }
        .alert("Naročnina ni uspela", isPresented: $failure.hasPodcastValue) { } message: { Text(failure ?? "") }
    }

    private struct Load: Hashable {
        var request: PodcastDirectoryModel.Request?
        var attempt: Int
    }

    @ViewBuilder private var overlay: some View {
        if model.podcasts.isEmpty, model.errorMessage == nil {
            if request == nil {
                ContentUnavailableView("Poišči podkast", systemImage: "magnifyingglass",
                                       description: Text("Vnesi ime oddaje, avtorja ali temo."))
            } else if model.isLoading || model.loaded != request {
                ProgressView("Nalaganje podkastov")
            } else {
                ContentUnavailableView("Ni zadetkov", systemImage: "magnifyingglass",
                                       description: Text("Poskusi z drugim imenom ali dodaj podkast z naslovom vira."))
            }
        }
    }

    private func load() async {
        await store.load()
        guard let request else { return model.clear() }
        let previous = model.loaded
        await model.load(request, country: locale.region?.identifier ?? "SI", service: store.service)
        guard !Task.isCancelled, previous != model.loaded, case .search = request else { return }
        PodcastSpeech.announce(String(localized: "Najdeni podkasti: \(model.podcasts.count)"))
    }

    private func open(_ podcast: DirectoryPodcast, isSubscribed: Bool) {
        origin = podcast.id
        route = isSubscribed ? .feed(podcast.id) : .preview(podcast)
    }

    private func subscribe(to podcast: DirectoryPodcast) {
        Task {
            do {
                let feed = try await store.subscribe(to: podcast.feedURL.absoluteString)
                PodcastSpeech.announce(String(localized: "Naročeno: \(feed.title)"))
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
