import SwiftUI

struct SpotifyRouteView: View {
    let route: SpotifyRoute

    var body: some View {
        switch route {
        case .list(let source): SpotifyListView(source: source)
        case .player: SpotifyPlayerView()
        case .add(let item): SpotifyPlaylistPicker(item: item)
        }
    }
}
