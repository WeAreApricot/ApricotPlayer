import SwiftUI

/// Position slider with times. VoiceOver sees one adjustable element that moves by a chosen time, not by a share of the length.
struct PositionControl: View {
    @Environment(Player.self) private var player
    @State private var draggedPosition = 0.0
    @State private var isDragging = false

    var body: some View {
        let length = max(player.duration ?? 0, 1)
        let position = isDragging ? draggedPosition : min(player.elapsed, length)

        VStack(spacing: 4) {
            Slider(value: $draggedPosition, in: 0...length, onEditingChanged: dragChanged)
            HStack {
                Text(PlaybackTime.clock(position))
                Spacer()
                Text("-\(PlaybackTime.clock(remaining(from: position)))")
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .disabled(!player.canSeek)
        .onChange(of: player.elapsed, initial: true, followPlayback)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Položaj")
        .accessibilityValue(
            Text("\(PlaybackTime.spoken(position)) od \(PlaybackTime.spoken(player.duration ?? 0)), preostane \(PlaybackTime.spoken(remaining(from: position)))")
        )
        .accessibilityAdjustableAction(adjust)
        .accessibilityAction(named: "Razveljavi skok", player.undoJump)
    }

    private func remaining(from position: Double) -> Double {
        let seconds = max((player.duration ?? 0) - position, 0)
        return player.preferences.remainingAtRate ? seconds / player.effectiveRate : seconds
    }

    private func followPlayback() {
        if !isDragging { draggedPosition = player.elapsed }
    }

    private func dragChanged(_ isEditing: Bool) {
        isDragging = isEditing
        if !isEditing { player.seek(to: draggedPosition) }
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let step = Double(player.preferences.sliderStep)
        switch direction {
        case .increment: player.seek(to: player.elapsed + step)
        case .decrement: player.seek(to: player.elapsed - step)
        @unknown default: break
        }
    }
}
