import SwiftUI

/// Speed in steps of 0.05. VoiceOver changes it with a swipe up or down.
struct RateControl: View {
    @Binding var rate: Double

    var body: some View {
        Stepper(value: $rate, in: PlaybackPreferences.rateRange, step: 0.05) {
            Label {
                LabeledContent("Hitrost", value: PlaybackTime.rate(rate))
            } icon: {
                Image(systemName: "gauge.with.dots.needle.67percent")
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Hitrost")
        .accessibilityValue(PlaybackTime.rate(rate))
        .accessibilityAdjustableAction(adjust)
        .accessibilityAction(named: "Običajna hitrost", reset)
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        let range = PlaybackPreferences.rateRange
        let change = switch direction {
        case .increment: 0.05
        case .decrement: -0.05
        @unknown default: 0.0
        }
        rate = min(max(((rate + change) * 100).rounded() / 100, range.lowerBound), range.upperBound)
    }

    private func reset() { rate = 1 }
}
