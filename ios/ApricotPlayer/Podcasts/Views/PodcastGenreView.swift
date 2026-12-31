import SwiftUI

struct PodcastGenreView: View {
    let genre: PodcastGenre
    let store: PodcastStore

    var body: some View {
        PodcastDirectoryResults(request: .genre(genre), store: store)
            .navigationTitle(genre.name)
    }
}
