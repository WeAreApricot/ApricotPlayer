import SwiftUI

struct TransitionsSection: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player

        Section {
            Toggle("Prelivanje med posnetki", isOn: $player.preferences.crossfades)
            if player.preferences.crossfades {
                Stepper(value: $player.preferences.crossfadeSeconds, in: PlaybackPreferences.crossfadeRange) {
                    LabeledContent("Trajanje prelivanja", value: PlaybackTime.spoken(Double(player.preferences.crossfadeSeconds)))
                }
                Toggle("Prelivanje tudi pri Prejšnja in Naslednja", isOn: $player.preferences.crossfadesManually)
            }
            Toggle("Kratko pojemanje pri premoru in nadaljevanju", isOn: $player.preferences.fadesPause)
        } header: {
            Text("Prehodi med posnetki")
        } footer: {
            Text("Brez prelivanja se naslednji posnetek pripravi vnaprej, da med posnetkoma ni premora. Prelivanje se ne uporabi pri radiu, IPTV in videu.")
        }
    }
}
