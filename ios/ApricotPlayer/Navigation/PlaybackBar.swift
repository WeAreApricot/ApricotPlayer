import SwiftUI

/// What is playing, above the tabs.
struct PlaybackBar: View {
    @Environment(Player.self) private var player
    let focus: AccessibilityFocusState<Bool>.Binding
    let open: () -> Void

    var body: some View {
        if let track = player.current {
            HStack {
                Button(action: open) {
                    HStack {
                        Image(systemName: "waveform").foregroundStyle(.tint)
                        Text(track.title).font(.headline).lineLimit(1)
                        Spacer(minLength: 0)
                    }
                    .contentShape(Rectangle())
                    .frame(minHeight: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Odpri predvajalnik, \(track.title)")
                .accessibilityFocused(focus)
                .accessibilityActions {
                    if player.canGoNext { Button("Naslednja vsebina") { player.next() } }
                    if player.canSeek { Button("Dodaj zaznamek") { player.addBookmark() } }
                    if BroadcastNow.handles(track) { Button("Povej, kaj se predvaja") { BroadcastNow.announce(for: player) } }
                    AnnouncementActions()
                }
                if player.canSeek {
                    PositionControl(compact: true)
                        .frame(minWidth: 80, idealWidth: 100, maxWidth: 130, minHeight: 44)
                        .accessibilityIdentifier("bar.position")
                }
                Button(player.isPlaying ? "Premor" : "Predvajaj", systemImage: player.isPlaying ? "pause.fill" : "play.fill") {
                    player.toggle()
                }
                .labelStyle(.iconOnly)
                .frame(minWidth: 44, minHeight: 44)
            }
            .padding(.horizontal)
        }
    }
}

extension View {
    /// Without anything to play there is no bar. The tabs keep their identity, so focus stays where it is.
    @ViewBuilder
    func playbackBar(isShown: Bool, focus: AccessibilityFocusState<Bool>.Binding, open: @escaping () -> Void) -> some View {
        if #available(iOS 26.1, *) {
            tabViewBottomAccessory(isEnabled: isShown) { PlaybackBar(focus: focus, open: open) }
        } else {
            // iOS 26.0 cannot hide the bar without rebuilding the tabs.
            tabViewBottomAccessory { PlaybackBar(focus: focus, open: open) }
        }
    }
}
