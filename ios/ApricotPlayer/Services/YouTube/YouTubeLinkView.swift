import SwiftUI

/// Opens what a YouTube address points to. The address alone has no title, so it is looked up first.
struct YouTubeLinkView: View {
    private enum Found {
        case videos([YouTubeItem], Int)
        case playlist(YouTubeItem)
    }

    @State private var found: Found?
    let link: YouTubeLink

    var body: some View {
        switch found {
        case .videos(let items, let index): YouTubePlayerView(items: items, startingAt: index)
        case .playlist(let playlist): YouTubeListView(source: .playlist(playlist))
        case nil:
            ProgressView("Nalaganje …")
                .navigationTitle("YouTube")
                .navigationBarTitleDisplayMode(.inline)
                .task { found = await find() }
        }
    }

    private func find() async -> Found {
        let api = YouTubeAPI.shared
        guard let key = link.video else {
            let key = link.playlist ?? ""
            let playlist = try? await api?.playlist(key)
            return .playlist(playlist ?? YouTubeItem(kind: .playlist, key: key, title: String(localized: "Seznam predvajanja")))
        }
        // A mix that YouTube makes on the spot has no list here, so only the video plays.
        if let list = link.playlist, let (videos, index) = await queue(list, with: key) { return .videos(videos, index) }
        let video = try? await api?.video(key)
        return .videos([video ?? YouTubeItem(kind: .video, key: key, title: "")], 0)
    }

    /// The playlist as far as the page with the video. In a very long one the search ends, so the video starts soon.
    private func queue(_ list: String, with key: String) async -> ([YouTubeItem], Int)? {
        var videos: [YouTubeItem] = [], next: String?
        for _ in 0..<10 {
            let source = YouTubeSource.playlist(YouTubeItem(kind: .playlist, key: list, title: ""))
            guard let page = try? await YouTubeAPI.shared?.page(source, after: next) else { return nil }
            videos += page.items
            if let index = videos.firstIndex(where: { $0.key == key }) { return (videos, index) }
            next = page.next
            if next == nil { return nil }
        }
        return nil
    }
}
