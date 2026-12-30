import SwiftUI

struct FilesDestinationView: View {
    let destination: FilesDestination

    var body: some View {
        switch destination {
        case .list(let scope): FileListView(scope: scope)
        case .albums: AlbumsView()
        case .artists: ArtistsView()
        case .folders: FoldersView()
        }
    }
}
