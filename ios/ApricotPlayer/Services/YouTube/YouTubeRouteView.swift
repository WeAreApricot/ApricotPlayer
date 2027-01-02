import SwiftUI

struct YouTubeRouteView: View {
    let route: YouTubeRoute

    var body: some View {
        switch route {
        case .list(let source): YouTubeListView(source: source)
        case .play(let items, let index): YouTubePlayerView(items: items, startingAt: index)
        case .add(let video): YouTubePlaylistPicker(video: video)
        }
    }
}
