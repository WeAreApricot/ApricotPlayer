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
                    NavigationLink("Skoči na odstotek", value: PlayerRoute.goToPercent)
                        .disabled(!player.canSeek)
                    NavigationLink("Hitri položaji", value: PlayerRoute.quickPositions)
                        .disabled(!player.canSeek)
                    Button("Razveljavi skok", action: player.undoJump)
                        .disabled(player.undoPosition == nil)
                    if !player.chapters.isEmpty {
                        Toggle(isOn: $player.isAudiobookMode) {
                            Text("Način zvočne knjige")
                            Text("Čas in dolžina štejeta v poglavju, Prejšnje in Naslednje se premikata po poglavjih.")
                        }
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
                NavigationLink("Skoči na mesto v vrsti", value: PlayerRoute.goToEntry)
                    .disabled(player.queue.entries.count < 2)
                RoutePickerRow()
                Button("Ustavi predvajanje", systemImage: "stop.fill", action: player.stopSoftly)
                    .disabled(player.phase == .idle)
            }
            SpeedPitchSection(sound: player.sound)
            AnnouncementSection()
            MediaTracksSection()
            EqualizerSection(sound: player.sound)
            ReplayGainSection(sound: player.sound)
            OutputSection(sound: player.sound)
            Section {
                NavigationLink("Nastavitve predvajanja", value: PlayerRoute.settings)
            }
        }
        .navigationTitle("Dodatne možnosti")
    }
}
