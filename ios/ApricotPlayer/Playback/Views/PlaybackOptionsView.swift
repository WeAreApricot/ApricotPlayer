import SwiftUI

struct PlaybackOptionsView: View {
    @Environment(Player.self) private var player

    var body: some View {
        @Bindable var player = player

        List {
            if !player.isLive {
                Section("Skoki") {
                    NavigationLink("Skoči na čas", value: PlayerRoute.goToTime)
                        .disabled(!player.canSeek)
                    Button("Razveljavi skok", action: player.undoJump)
                        .disabled(player.undoPosition == nil)
                    if !player.chapters.isEmpty {
                        Button("Prejšnje poglavje", action: player.previousChapter)
                        Button("Naslednje poglavje", action: player.nextChapter)
                    }
                }
                LoopSection()
            }
            Section("Predvajanje") {
                Picker("Ponavljanje", selection: $player.preferences.repeatMode) {
                    ForEach(RepeatMode.allCases) { Text($0.title) }
                }
                RoutePickerRow()
                Button("Ustavi predvajanje", systemImage: "stop.fill", action: player.stop)
                    .disabled(player.phase == .idle)
            }
            MediaTracksSection()
            EqualizerSection(sound: player.sound)
            ReplayGainSection(sound: player.sound)
            Section {
                NavigationLink("Nastavitve predvajanja", value: PlayerRoute.settings)
            }
        }
        .navigationTitle("Dodatne možnosti")
    }
}
