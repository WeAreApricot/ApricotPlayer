import SwiftUI

/// Reading order: back, play or pause, forward, previous, next.
struct TransportControls: View {
    @Environment(Player.self) private var player

    var body: some View {
        VStack(spacing: 16) {
            HStack(spacing: 32) {
                if !player.isLive {
                    TransportButton(
                        title: "Nazaj \(PlaybackTime.spoken(Double(player.preferences.skipBack)))",
                        symbol: "gobackward.\(player.preferences.skipBack)",
                        action: player.skipBack
                    )
                    .disabled(!player.canSeek)
                    .accessibilitySortPriority(3)
                }
                PlayPauseButton()
                    .accessibilitySortPriority(2)
                if !player.isLive {
                    TransportButton(
                        title: "Naprej \(PlaybackTime.spoken(Double(player.preferences.skipForward)))",
                        symbol: "goforward.\(player.preferences.skipForward)",
                        action: player.skipForward
                    )
                    .disabled(!player.canSeek)
                    .accessibilitySortPriority(1)
                }
            }
            // The taller middle button would otherwise be read before the button to its left.
            .accessibilityElement(children: .contain)
            HStack(spacing: 32) {
                TransportButton(title: player.isAudiobookMode && !player.chapters.isEmpty ? "Prejšnje poglavje" : "Prejšnja vsebina", symbol: "backward.end.fill", action: player.previous)
                    .disabled(!player.canGoPrevious)
                TransportButton(title: player.hasNextChapter ? "Naslednje poglavje" : "Naslednja vsebina", symbol: "forward.end.fill", action: player.next)
                    .disabled(!player.canGoNext)
            }
        }
    }
}
