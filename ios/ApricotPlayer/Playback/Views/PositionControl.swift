import SwiftUI

/// Position slider with times. VoiceOver sees one adjustable element that moves by a chosen time, not by a share of the length.
struct PositionControl: View {
    var compact = false
    @Environment(Player.self) private var player
    @State private var draggedPosition = 0.0
    @State private var isDragging = false

    var body: some View {
        let length = max(player.shownDuration ?? 0, 1)
        let position = isDragging ? draggedPosition : min(player.shownElapsed, length)

        VStack(spacing: 4) {
            Slider(value: $draggedPosition, in: 0...length, onEditingChanged: dragChanged)
            if !compact {
                HStack {
                    Text(PlaybackTime.clock(position))
                    Spacer()
                    Text("-\(PlaybackTime.clock(player.remaining(from: position)))")
                }
                .font(.footnote)
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
        }
        .disabled(!player.canSeek)
        .onChange(of: player.shownElapsed, initial: true, followPlayback)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(player.shownChapter == nil ? "Položaj" : "Položaj v poglavju")
        .accessibilityValue(
            Text("\(PlaybackTime.spoken(position)) od \(PlaybackTime.spoken(player.shownDuration ?? 0)), preostane \(PlaybackTime.spoken(player.remaining(from: position)))")
        )
        .accessibilityAdjustableAction(adjust)
        .accessibilityAction(named: "Razveljavi skok", player.undoJump)
    }

    private func followPlayback() {
        if !isDragging { draggedPosition = player.shownElapsed }
    }

    private func dragChanged(_ isEditing: Bool) {
        isDragging = isEditing
        if !isEditing { player.seekShown(to: draggedPosition) }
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
