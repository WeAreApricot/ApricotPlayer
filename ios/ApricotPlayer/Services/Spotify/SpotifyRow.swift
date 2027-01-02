import SwiftUI

struct SpotifyRow: View {
    @State private var message: String?
    let item: SpotifyItem
    let add: () -> Void
    let open: () -> Void

    var body: some View {
        ServiceRow(
            title: item.title, detail: item.detail, artwork: item.artwork, symbol: item.kind.symbol,
            pictureSize: CGSize(width: 48, height: 48), opensList: !item.isPlayable, action: open
        )
        .swipeActions { if item.isPlayable { playbackActions } }
        .contextMenu {
            if item.isPlayable { playbackActions }
            Link(destination: item.link) { Label("Odpri v Spotifyju", systemImage: "arrow.up.right.square") }
            ShareLink(item: item.link)
        }
        .errorAlert($message)
    }

    @ViewBuilder private var playbackActions: some View {
        Button("Dodaj v vrsto", systemImage: "text.append", action: queue)
        Button("Dodaj na seznam", systemImage: "text.badge.plus", action: add)
    }

    private func queue() {
        Task {
            do {
                try await SpotifyAPI.shared?.queue(item)
                Announcer.post(String(localized: "Dodano v vrsto"), short: String(localized: "Dodano"))
            } catch {
                message = error.localizedDescription
            }
        }
    }
}
