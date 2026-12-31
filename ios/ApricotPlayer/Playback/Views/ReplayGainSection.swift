import SwiftUI

struct ReplayGainSection: View {
    @Environment(Player.self) private var player
    @Bindable var sound: SoundSettings

    var body: some View {
        Section {
            Picker("ReplayGain", selection: $sound.value.replayGain) {
                ForEach(ReplayGainMode.allCases) { Text($0.title) }
            }
            if player.phase == .ready {
                if sound.status == .unavailable {
                    Text("Pri trenutni vsebini izenačevalnik in ReplayGain nista na voljo.")
                } else if sound.value.replayGain != .off, sound.tags != nil {
                    if let decibels = sound.replayGain {
                        LabeledContent("Prilagoditev glasnosti", value: text(decibels))
                    } else {
                        Text("Trenutna datoteka nima podatkov ReplayGain.")
                    }
                }
            }
        } header: {
            Text("Enakomerna glasnost")
        } footer: {
            Text("Uporabi podatke ReplayGain, shranjene v lokalnih datotekah MP3, M4A in FLAC.")
        }
    }

    private func text(_ decibels: Double) -> String {
        let number = abs(decibels).formatted(.number.precision(.fractionLength(1)))
        return decibels < 0 ? String(localized: "minus \(number) decibela") : String(localized: "plus \(number) decibela")
    }
}
