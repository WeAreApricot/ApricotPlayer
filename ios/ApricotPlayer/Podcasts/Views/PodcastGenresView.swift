import SwiftUI

struct PodcastGenresView: View {
    let store: PodcastStore
    @State private var route: PodcastRoute?
    @State private var origin: String?
    @State private var genres = PodcastGenre.allCases.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    @AccessibilityFocusState private var focus: String?

    var body: some View {
        List(genres) { genre in
            Button {
                open(genre)
            } label: {
                HStack {
                    Text(genre.name)
                    Spacer()
                    PodcastDisclosure()
                }
            }
            .tint(.primary)
            .accessibilityFocused($focus, equals: genre.name)
            .id(genre.name)
        }
        .navigationTitle("Priljubljeno po temah")
        .modifier(PodcastNavigation(route: $route, focus: $focus, origin: origin, order: genres.map(\.name), store: store))
    }

    private func open(_ genre: PodcastGenre) {
        origin = genre.name
        route = .genre(genre)
    }
}
