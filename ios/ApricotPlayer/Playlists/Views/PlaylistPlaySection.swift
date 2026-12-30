import SwiftUI

struct PlaylistPlaySection: View {
    let tracks: [Track]
    @Environment(Player.self) private var player

    var body: some View {
        Section {
            Button("Predvajaj vse", systemImage: "play.fill") { player.playAll(tracks) }
            Button("Premešaj in predvajaj", systemImage: "shuffle") { player.playAll(tracks.shuffled()) }
            PreviewListButton(tracks: tracks)
        }
    }
}
