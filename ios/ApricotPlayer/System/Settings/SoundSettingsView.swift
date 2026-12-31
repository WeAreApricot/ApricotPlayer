import SwiftUI

struct SoundSettingsView: View {
    @Environment(Player.self) private var player

    var body: some View {
        Form {
            EqualizerSection(sound: player.sound)
            ReplayGainSection(sound: player.sound)
            OutputSection(sound: player.sound)
        }
        .navigationTitle("Zvok")
    }
}
