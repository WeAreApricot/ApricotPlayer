import SwiftUI

struct EqualizerBandSlider: View {
    let frequency: Double
    @Binding var gain: Double

    var body: some View {
        EffectSlider(
            title: "\(Int(frequency)) Hz", value: $gain, range: AudioEffects.gainRange, step: 1,
            valueText: ToolText.decibels(gain)
        )
        // A swipe up or down changes one decibel. These actions are the faster way.
        .accessibilityAction(named: "Povečaj za 3 decibele") { change(by: 3) }
        .accessibilityAction(named: "Zmanjšaj za 3 decibele") { change(by: -3) }
        .accessibilityAction(named: "Nastavi na 0 decibelov") { gain = 0 }
    }

    private func change(by decibels: Double) {
        gain = min(max(gain + decibels, AudioEffects.gainRange.lowerBound), AudioEffects.gainRange.upperBound)
    }
}
