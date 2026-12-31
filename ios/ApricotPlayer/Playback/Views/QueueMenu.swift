import SwiftUI

struct QueueMenu: View {
    @Binding var isConfirmingClear: Bool
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player

        Menu("Možnosti vrste", systemImage: "ellipsis") {
            Picker("Ponavljanje", selection: $player.preferences.repeatMode) {
                ForEach(RepeatMode.allCases) { Text($0.title) }
            }
            Button("Premešaj preostale", systemImage: "shuffle", action: player.shuffleUpcoming)
                .disabled(!player.queue.hasUpcoming)
            Button("Odstrani preostale", systemImage: "text.badge.minus", action: player.clearUpcoming)
                .disabled(!player.queue.hasUpcoming)
            Button("Počisti vrsto", systemImage: "trash", role: .destructive, action: confirmClear)
                .disabled(player.queue.entries.isEmpty)
        }
    }

    private func confirmClear() { isConfirmingClear = true }
}
