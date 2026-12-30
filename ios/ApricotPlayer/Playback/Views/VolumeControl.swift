import SwiftUI

/// Volume of the player itself, under the volume of the phone. One swipe up or down changes five percent.
struct VolumeControl: View {
    @Binding var percent: Int

    var body: some View {
        Label {
            VStack(alignment: .leading) {
                LabeledContent("Glasnost predvajalnika", value: PlaybackVolume.text(percent))
                Slider(value: share, in: 0...1, step: 0.05) { Text("Glasnost predvajalnika") }
            }
        } icon: {
            Image(systemName: "speaker.wave.2")
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Glasnost predvajalnika")
        .accessibilityValue(PlaybackVolume.text(percent))
        .accessibilityAdjustableAction { direction in
            switch direction {
            case .increment: change(by: 5)
            case .decrement: change(by: -5)
            @unknown default: break
            }
        }
        .accessibilityAction(named: "Polna glasnost") { percent = 100 }
    }

    private var share: Binding<Double> {
        Binding { Double(percent) / 100 } set: { percent = Int(($0 * 100).rounded()) }
    }

    private func change(by amount: Int) { percent = min(max(percent + amount, 0), 100) }
}
