import SwiftUI

/// Playback settings. It can also be pushed from the app's main settings.
struct PlaybackSettingsView: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player
        @Bindable var sound = player.sound

        Form {
            Section("Skoki") {
                SecondsPicker(title: "Skok nazaj", choices: PlaybackPreferences.skipChoices, selection: $player.preferences.skipBack)
                SecondsPicker(title: "Skok naprej", choices: PlaybackPreferences.skipChoices, selection: $player.preferences.skipForward)
                SecondsPicker(title: "Korak drsnika z VoiceOverjem", choices: PlaybackPreferences.sliderStepChoices, selection: $player.preferences.sliderStep)
                Picker("Gumba na zaklenjenem zaslonu", selection: $player.preferences.lockScreenSkips) {
                    Text("Skok po času").tag(true)
                    Text("Prejšnja in naslednja vsebina").tag(false)
                }
            }
            Section("Nadaljevanje") {
                Toggle("Nadaljuj na shranjenem mestu", isOn: $player.preferences.remembersPosition)
                SecondsPicker(title: "Vrni po premoru", choices: PlaybackPreferences.rewindChoices, selection: $player.preferences.rewindAfterPause)
                Toggle("Samodejno predvajaj naslednjo vsebino", isOn: $player.preferences.advancesAutomatically)
                Toggle("Pred izklopom časovnika postopno utišaj", isOn: $player.preferences.fadesBeforeSleep)
            }
            Section("Hitrost") {
                RateControl(rate: $player.preferences.rate)
                Picker("Višina zvoka", selection: $player.preferences.pitch) {
                    ForEach(PitchMode.allCases) { Text($0.title) }
                }
                PitchControl(title: "Privzeta višina", semitones: $sound.value.defaultPitch)
                Toggle("Preostali čas glede na hitrost", isOn: $player.preferences.remainingAtRate)
            }
            TransitionsSection()
            Section {
                Toggle("Preskoči tišino", isOn: $player.preferences.skipsSilence)
                Picker("Ojačaj govor", selection: $player.preferences.voiceBoost) {
                    ForEach(PlaybackPreferences.boostChoices, id: \.self) { decibels in
                        if decibels == 0 {
                            Text("Izklopljeno")
                        } else {
                            Text("Plus \(decibels) dB").accessibilityLabel("Plus \(decibels) decibelov")
                        }
                    }
                }
                Toggle("Beri podnapise", isOn: $player.preferences.readsSubtitles)
            } header: {
                Text("Govor")
            } footer: {
                Text("Preskok tišine deluje pri datotekah v napravi. Ojačitev ne deluje pri tokovih HLS. Branje podnapisov uporabi izbrane podnapise v posnetku.")
            }
            Section("Epizode podkastov") {
                SecondsPicker(title: "Preskoči uvod", choices: [0, 10, 15, 30, 45, 60, 90, 120], selection: $player.preferences.skipIntro)
                SecondsPicker(title: "Preskoči zaključek", choices: [0, 10, 15, 30, 45, 60, 90, 120], selection: $player.preferences.skipOutro)
            }
            Section {
                Toggle("Samodejna slika v sliki", isOn: $player.preferences.startsPictureInPicture)
            } header: {
                Text("Video")
            } footer: {
                Text("Ko med gledanjem videa zapustiš aplikacijo, se slika nadaljuje v majhnem oknu. Če je izklopljeno, se v ozadju nadaljuje samo zvok.")
            }
        }
        .navigationTitle("Nastavitve predvajanja")
    }
}
