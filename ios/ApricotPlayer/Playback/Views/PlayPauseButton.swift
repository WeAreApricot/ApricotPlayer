import SwiftUI

/// One button that keeps its identity, so VoiceOver focus stays when the state changes.
struct PlayPauseButton: View {
    @Environment(Player.self) private var player

    var body: some View {
        Button(action: player.toggle) {
            Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                .font(.largeTitle)
                .imageScale(.large)
                .scaleEffect(1.4)
                .frame(minWidth: 72, minHeight: 72)
                .contentShape(.circle)
        }
        .overlay(alignment: .bottom) {
            if isWaiting {
                ProgressView().accessibilityHidden(true)
            }
        }
        .accessibilityLabel(player.isPlaying ? "Premor" : "Predvajaj")
        .accessibilityValue(isWaiting ? Text("Nalaganje") : Text(verbatim: ""))
        .accessibilityAddTraits(.startsMediaSession)
        .accessibilityActions { AnnouncementActions() }
        // Only on this screen, where nothing else needs the space bar.
        .keyboardShortcut(.space, modifiers: [])
    }

    private var isWaiting: Bool { player.phase == .loading || player.isBuffering }
}
