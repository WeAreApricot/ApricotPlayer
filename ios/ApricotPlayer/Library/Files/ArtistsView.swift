import SwiftUI

struct ArtistsView: View {
    @Environment(Library.self) private var library
    @State private var query = ""

    var body: some View {
        let artists = FileAlbum.artists(in: library.tracks).filter { query.isEmpty || $0.name.localizedStandardContains(query) }
        ReturningList(rowIDs: artists.map(\.name)) { navigator in
            ForEach(artists, id: \.name) { artist in
                OpenRow(title: artist.name, symbol: "person", detail: String(localized: "Število posnetkov: \(artist.count)")) {
                    navigator.open(FileScope.artist(artist.name), from: artist.name)
                }
                .accessibilityFocused(navigator.focus, equals: artist.name)
                .id(artist.name)
            }
            if artists.isEmpty { ContentUnavailableView("Ni izvajalcev", systemImage: "person") }
        } screen: { (scope: FileScope) in
            FileListView(scope: scope)
        }
        .navigationTitle("Izvajalci")
        .searchable(text: $query, prompt: "Izvajalec")
    }
}
