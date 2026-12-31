import SwiftUI

/// Full player for a sheet. It owns its navigation and closes itself.
struct PlayerView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            PlayerContent()
                .navigationTitle("Predvajalnik")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Zapri", systemImage: "xmark", role: .close, action: close)
                    }
                }
                .navigationDestination(for: PlayerRoute.self) { route in
                    switch route {
                    case .queue: QueueView()
                    case .chapters: ChaptersView()
                    case .sleepTimer: SleepTimerView()
                    case .options: PlaybackOptionsView()
                    case .settings: PlaybackSettingsView()
                    case .goToTime: GoToTimeView()
                    case .lyrics:
                        if let track = player.current { LyricsView(track: track).id(track.id) }
                    case .tempo:
                        if let track = player.current { TempoView(track: track).id(track.id) }
                    case .goToPercent: GoToPercentView()
                    case .goToEntry: GoToEntryView()
                    case .quickPositions: QuickPositionsView()
                    }
                }
        }
        .onChange(of: player.errorText, initial: true, player.acknowledgeError)
        .accessibilityAction(.magicTap, player.toggle)
    }

    private func close() { dismiss() }
}
