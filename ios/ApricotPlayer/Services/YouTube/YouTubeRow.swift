import SwiftUI

struct YouTubeRow: View {
    /// The smallest picture YouTube allows to start a video.
    private static let picture = CGSize(width: 124, height: 70)

    let item: YouTubeItem
    /// Missing when the video cannot be added to a playlist.
    let add: (() -> Void)?
    let open: () -> Void

    var body: some View {
        ServiceRow(
            title: item.title, detail: item.detail, artwork: item.artwork, symbol: item.symbol,
            pictureSize: Self.picture, opensList: item.kind != .video, action: open
        )
        .swipeActions { if let add, item.kind == .video { addButton(add) } }
        .contextMenu {
            if let add, item.kind == .video { addButton(add) }
            Link(destination: item.link) { Label("Odpri na YouTubu", systemImage: "arrow.up.right.square") }
            ShareLink(item: item.link)
        }
    }

    private func addButton(_ add: @escaping () -> Void) -> some View {
        Button("Dodaj na seznam", systemImage: "text.badge.plus", action: add)
    }
}
