import SwiftUI

struct PlayerContent: View {
    @Environment(Player.self) private var player
    @AccessibilityFocusState private var isTitleFocused: Bool

    var body: some View {
        if let track = player.current {
            List {
                Section {
                    VStack(spacing: 20) {
                        PlayerArtwork(track: track)
                        PlayerTitle(track: track)
                            .accessibilityFocused($isTitleFocused)
                        if let error = player.errorText {
                            PlaybackErrorView(text: error)
                        }
                        if player.isLive {
                            LiveStatusView()
                        } else {
                            PositionControl()
                        }
                        TransportControls()
                    }
                    .frame(maxWidth: 600)
                    .frame(maxWidth: .infinity)
                    .buttonStyle(.borderless)
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
                .listRowInsets(.horizontal, 0)

                BroadcastPlayerSection(track: track)
                PlayerActions()
            }
            .accessibilityDefaultFocus($isTitleFocused, true)
        } else {
            ContentUnavailableView(
                "Nič se ne predvaja",
                systemImage: "waveform",
                description: Text("Izberi posnetek v knjižnici ali poišči novega.")
            )
        }
    }
}
