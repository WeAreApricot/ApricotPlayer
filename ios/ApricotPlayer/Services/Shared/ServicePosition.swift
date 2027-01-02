import SwiftUI

/// The position in what an online service plays. VoiceOver moves it by the step
/// chosen in the settings, as in the player.
struct ServicePosition: View {
    let position: Double
    let duration: Double
    let step: Double
    let seek: (Double) -> Void
    @State private var dragged = 0.0
    @State private var isDragging = false

    var body: some View {
        let shown = min(isDragging ? dragged : position, duration)
        VStack(spacing: 4) {
            Slider(value: $dragged, in: 0...duration) { isEditing in
                isDragging = isEditing
                if !isEditing { seek(dragged) }
            }
            HStack {
                Text(PlaybackTime.clock(shown))
                Spacer()
                Text("-\(PlaybackTime.clock(duration - shown))")
            }
            .font(.footnote)
            .monospacedDigit()
            .foregroundStyle(.secondary)
        }
        .onChange(of: position, initial: true) { if !isDragging { dragged = position } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Položaj")
        .accessibilityValue(
            Text("\(PlaybackTime.spoken(shown)) od \(PlaybackTime.spoken(duration)), preostane \(PlaybackTime.spoken(duration - shown))")
        )
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: seek(min(shown + step, duration))
            case .decrement: seek(max(shown - step, 0))
            @unknown default: break
            }
        }
    }
}
