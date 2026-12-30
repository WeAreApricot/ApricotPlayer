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
                    }
                }
        }
        .onChange(of: player.errorText, initial: true, player.acknowledgeError)
        .accessibilityAction(.magicTap, player.toggle)
    }

    private func close() { dismiss() }
}
