import SwiftUI

/// The same commands for the context menu and the VoiceOver actions rotor.
struct QueueRowActions: View {
    let entry: QueueEntry
    let index: Int
    let moved: () -> Void
    let remove: () -> Void
    @Environment(Player.self) private var player

    var body: some View {
        if index > 0 {
            Button("Premakni višje", systemImage: "arrow.up", action: moveUp)
        }
        if index + 1 < player.queue.entries.count {
            Button("Premakni nižje", systemImage: "arrow.down", action: moveDown)
        }
        if canMoveNext {
            Button("Predvajaj naslednje", systemImage: "text.line.first.and.arrowtriangle.forward", action: moveNext)
        }
        Button("Odstrani iz vrste", systemImage: "trash", role: .destructive, action: remove)
    }

    private var canMoveNext: Bool {
        guard let current = player.queue.currentIndex else { return false }
        return index != current && index != current + 1
    }

    private func moveUp() {
        player.shiftEntry(entry.id, by: -1)
        moved()
    }

    private func moveDown() {
        player.shiftEntry(entry.id, by: 1)
        moved()
    }

    private func moveNext() {
        player.moveEntryNext(entry.id)
        moved()
    }
}
