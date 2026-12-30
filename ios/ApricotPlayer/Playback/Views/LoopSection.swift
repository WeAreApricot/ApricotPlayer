import SwiftUI

struct LoopSection: View {
    @Environment(Player.self) private var player

    var body: some View {
        Section {
            Button(action: player.setLoopStart) {
                LabeledContent("Nastavi začetek A", value: text(player.loop.start))
            }
            .disabled(!player.canSeek)
            Button(action: player.setLoopEnd) {
                LabeledContent("Nastavi konec B", value: text(player.loop.end))
            }
            .disabled(player.loop.start == nil)
            Button("Izklopi ponavljanje odlomka", action: player.clearLoop)
                .disabled(player.loop == LoopRange())
        } header: {
            Text("Ponavljanje odlomka A–B")
        } footer: {
            Text("Nastavi začetek, poslušaj do konca odlomka in nastavi konec. Skok iz odlomka ponavljanje izklopi.")
        }
    }

    private func text(_ seconds: Double?) -> String {
        seconds.map(PlaybackTime.spoken) ?? String(localized: "Ni nastavljeno")
    }
}
