import SwiftUI

struct VaultTrackRows: View {
    let tracks: [Track]

    @Environment(Player.self) private var player

    var body: some View {
        if tracks.count > 1 {
            Button("Predvajaj vse", systemImage: "play.fill") { player.playAll(tracks) }
        }
        ForEach(tracks.enumerated(), id: \.element.id) { index, track in
            // The context lets the next episode follow.
            TrackRow(track: track, context: tracks, index: index)
        }
    }
}
