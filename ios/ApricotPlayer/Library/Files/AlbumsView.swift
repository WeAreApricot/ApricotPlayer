import SwiftUI

struct AlbumsView: View {
    @Environment(Library.self) private var library
    @State private var query = ""

    var body: some View {
        let albums = FileAlbum.albums(in: library.tracks).filter {
            query.isEmpty || $0.id.name.localizedStandardContains(query) || $0.id.artist.localizedStandardContains(query)
        }
        ReturningList(rowIDs: albums.map(\.rowID)) { navigator in
            ForEach(albums) { album in
                OpenRow(title: album.id.name, symbol: "square.stack", detail: album.detail) {
                    navigator.open(FileScope.album(album.id), from: album.rowID)
                }
                .accessibilityFocused(navigator.focus, equals: album.rowID)
                .id(album.rowID)
            }
            if albums.isEmpty { ContentUnavailableView("Ni albumov", systemImage: "square.stack") }
        } screen: { (scope: FileScope) in
            FileListView(scope: scope)
        }
        .navigationTitle("Albumi")
        .searchable(text: $query, prompt: "Album ali izvajalec")
    }
}

private extension FileAlbum {
    var rowID: String { "\(id.name)\n\(id.artist)" }
    var detail: String {
        id.artist.isEmpty
            ? String(localized: "Število skladb: \(count)")
            : String(localized: "\(id.artist), število skladb: \(count)")
    }
}
