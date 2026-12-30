import SwiftUI

struct TimePointSection: View {
    let title: LocalizedStringResource
    let useCurrentTitle: LocalizedStringResource
    @Binding var seconds: Double
    let range: ClosedRange<Double>
    let step: Double
    let isPositionAvailable: Bool
    /// Read only when needed, so playback does not redraw the form.
    let currentPosition: () -> Double

    var body: some View {
        Section {
            TextField(value: $seconds, format: ClockTimeFormat(), prompt: Text("0:00")) {
                Text(title)
            }
            .keyboardType(.numbersAndPunctuation)
            Stepper(value: $seconds, in: range, step: step) {
                Text("Prilagodi")
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("\(Text(title)), prilagodi"))
            .accessibilityValue(ToolText.spokenTime(seconds))
            .accessibilityAdjustableAction(adjust)
            Button(action: useCurrent) {
                Label { Text(useCurrentTitle) } icon: { Image(systemName: "location") }
            }
            .disabled(!isPositionAvailable)
        } header: {
            Text(title)
        }
        .onChange(of: seconds) {
            seconds = min(max(seconds, range.lowerBound), range.upperBound)
        }
    }

    private func useCurrent() {
        seconds = currentPosition()
    }

    private func adjust(_ direction: AccessibilityAdjustmentDirection) {
        switch direction {
        case .increment: seconds = min(seconds + step, range.upperBound)
        case .decrement: seconds = max(seconds - step, range.lowerBound)
        @unknown default: break
        }
    }
}
