import SwiftUI

struct EffectSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let range: ClosedRange<Double>
    let step: Double
    let valueText: String

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent(title, value: valueText)
            Slider(value: $value, in: range, step: step) {
                Text(title)
            }
        }
        // One element in which one swipe changes one step, instead of the slider's own larger jumps.
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(valueText)
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: step)
            case .decrement: change(by: -step)
            @unknown default: break
            }
        }
    }

    private func change(by amount: Double) {
        let steps = ((value + amount) / step).rounded()
        value = min(max(steps * step, range.lowerBound), range.upperBound)
    }
}
