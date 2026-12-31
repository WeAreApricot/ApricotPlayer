import SwiftUI

/// The exact episode or podcast behind a notice, also when the app was just launched by it.
struct NoticeTargetView: View {
    let target: NoticeTarget
    private let store = PodcastStore.shared
    /// Kept, so the screen does not change under the listener when a refresh drops an old episode.
    @State private var episode: PodcastEpisodeContext?

    var body: some View {
        Group {
            switch target {
            case .downloads: DownloadsView()
            case .feed(let id):
                if store.isLoaded { PodcastFeedView(feedID: id, store: store) } else { loading }
            case .episode(let id):
                if let context = episode ?? store.context(of: id) {
                    PodcastEpisodeView(autoplay: false, context: context, store: store)
                } else if store.isLoaded {
                    ContentUnavailableView(
                        "Epizode ni več", systemImage: "mic.slash",
                        description: Text("Vir je ne objavlja več ali pa podkasta ne spremljaš več.")
                    )
                } else {
                    loading
                }
            }
        }
        .task {
            await store.load()
            if case .episode(let id) = target, episode == nil { episode = store.context(of: id) }
        }
    }

    private var loading: some View { ProgressView("Nalaganje podkastov") }
}
