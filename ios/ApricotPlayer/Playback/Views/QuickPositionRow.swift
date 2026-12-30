import SwiftUI

struct QuickPositionRow: View {
    let slot: Int
    @Environment(Player.self) private var player

    var body: some View {
        Button(action: activate) {
            LabeledContent("Hitri položaj \(slot)") {
                if let seconds {
                    Text(PlaybackTime.clock(seconds)).accessibilityLabel(PlaybackTime.spoken(seconds))
                } else {
                    Text("Prazen")
                }
            }
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .contextMenu { actions }
        .accessibilityActions { actions }
    }

    private var seconds: Double? { player.current.flatMap { player.quickPositions[slot, $0] } }

    @ViewBuilder private var actions: some View {
        if seconds != nil {
            Button("Nastavi na trenutni položaj", systemImage: "mappin", action: set)
            Button("Izprazni", systemImage: "trash", role: .destructive, action: clear)
        }
    }

    private func activate() {
        if seconds == nil { set() } else { player.openQuickPosition(slot) }
    }

    private func set() { player.setQuickPosition(slot) }

    private func clear() {
        guard let track = player.current else { return }
        player.quickPositions[slot, track] = nil
        player.announce(String(localized: "Hitri položaj \(slot) je prazen"))
    }
}
