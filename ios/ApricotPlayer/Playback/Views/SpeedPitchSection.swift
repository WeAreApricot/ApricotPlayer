import SwiftUI

struct SpeedPitchSection: View {
    @Environment(Player.self) private var player
    @Bindable var sound: SoundSettings

    var body: some View {
        @Bindable var player = player

        Section {
            if !player.isLive { RateControl(rate: $player.rate) }
            if player.canSetPodcastRate {
                Toggle("Hitrost velja samo za ta podkast", isOn: $player.hasPodcastRate)
            }
            PitchControl(title: "Višina", semitones: $sound.value.pitch)
                .disabled(sound.canProcess == false)
            Button("Ponastavi hitrost in višino", action: player.resetSpeedAndPitch)
        } header: {
            Text("Hitrost in višina")
        } footer: {
            if sound.canProcess == false {
                Text("Pri tej vsebini višine ni mogoče spremeniti, ker iOS pri tokovih HLS aplikaciji ne da dekodiranega zvoka.")
            } else {
                Text("Višina se spremeni v poltonih in ne vpliva na hitrost. Ponastavitev vrne običajno hitrost in privzeto višino iz nastavitev.")
            }
        }
    }
}
