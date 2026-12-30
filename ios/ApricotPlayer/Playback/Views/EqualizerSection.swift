import SwiftUI

struct EqualizerSection: View {
    @Bindable var sound: SoundSettings

    var body: some View {
        Section {
            Toggle("Izenačevalnik", isOn: $sound.value.isEqualizerEnabled)
            if sound.value.isEqualizerEnabled {
                Picker("Prednastavitev", selection: $sound.value.preset) {
                    ForEach(EqualizerPreset.allCases) { Text($0.title).tag(EqualizerPreset?.some($0)) }
                    if sound.value.offersCustom {
                        Text("Po meri").tag(EqualizerPreset?.none)
                    }
                }
                DisclosureGroup("Posamezni frekvenčni pasovi") {
                    ForEach(AudioEffects.frequencies.enumerated(), id: \.element) { index, frequency in
                        EqualizerBandSlider(frequency: frequency, gain: $sound.value.gains[index])
                    }
                }
            }
        } header: {
            Text("Izenačevalnik")
        } footer: {
            Text("Deluje pri lokalnih datotekah. Ob ojačanju pasov se skupna glasnost zniža, da zvok ni popačen.")
        }
    }
}
