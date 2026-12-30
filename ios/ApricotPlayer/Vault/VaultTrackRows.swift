import SwiftUI

struct VaultTrackRows: View {
    let tracks: [Track]
    /// Moves VoiceOver to the first row.
    var focus: AccessibilityFocusState<Bool>.Binding?

    @Environment(Player.self) private var player

    var body: some View {
        if tracks.count > 1 {
            Button("Predvajaj vse", systemImage: "play.fill") { player.playAll(tracks) }
                .modifier(VaultRowFocus(focus: focus))
        }
        ForEach(tracks.enumerated(), id: \.element.id) { index, track in
            // The context lets the next episode follow.
            TrackRow(track: track, context: tracks, index: index)
                .modifier(VaultRowFocus(focus: tracks.count == 1 ? focus : nil))
        }
    }
}

private struct VaultRowFocus: ViewModifier {
    let focus: AccessibilityFocusState<Bool>.Binding?

    func body(content: Content) -> some View {
        if let focus { content.accessibilityFocused(focus) } else { content }
    }
}
