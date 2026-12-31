import SwiftUI

struct PreviewLengthStepper: View {
    @Binding var seconds: Int

    var body: some View {
        Stepper(value: $seconds, in: PreviewSettings.range, step: 5) {
            LabeledContent("Dolžina predogleda", value: PlaybackTime.spoken(Double(seconds)))
        }
        .accessibilityLabel("Dolžina predogleda")
        .accessibilityValue(PlaybackTime.spoken(Double(seconds)))
    }
}
