import SwiftUI

struct PodcastDestination: View {
    let route: PodcastRoute
    let store: PodcastStore

    var body: some View {
        switch route {
        case .search: PodcastSearchView(query: "", store: store)
        case .genres: PodcastGenresView(store: store)
        case .genre(let genre): PodcastGenreView(genre: genre, store: store)
        case .newEpisodes: PodcastNewEpisodesView(store: store)
        case .feed(let id): PodcastFeedView(feedID: id, store: store)
        case .preview(let podcast): PodcastPreviewView(podcast: podcast, store: store)
        case .episode(let context): PodcastEpisodeView(context: context, store: store)
        }
    }
}
