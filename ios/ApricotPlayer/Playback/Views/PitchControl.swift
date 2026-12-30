import SwiftUI

/// Pitch in semitones. VoiceOver changes it with a swipe up or down.
struct PitchControl: View {
    let title: LocalizedStringResource
    @Binding var semitones: Int

    var body: some View {
        Stepper(value: $semitones, in: PlaybackSound.pitchRange) {
            LabeledContent { Text(text) } label: { Text(title) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(title))
        .accessibilityValue(text)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: 1)
            case .decrement: change(by: -1)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Izvirna višina") { semitones = 0 }
    }

    private var text: String { ToolText.semitones(Double(semitones)) }

    private func change(by amount: Int) {
        let range = PlaybackSound.pitchRange
        semitones = min(max(semitones + amount, range.lowerBound), range.upperBound)
    }
}
