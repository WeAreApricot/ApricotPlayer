import SwiftUI

struct MediaTracksSection: View {
    @Environment(Player.self) private var player

    var body: some View {
        if player.audioOptions.count > 1 {
            Section("Zvočna sled") {
                ForEach(player.audioOptions) { option in
                    ChoiceButton(title: "\(option.name)", isSelected: player.selectedAudio == option.id) {
                        player.selectAudio(option.id)
                    }
                }
            }
        }
        if !player.subtitleOptions.isEmpty {
            Section("Podnapisi") {
                ChoiceButton(title: "Brez podnapisov", isSelected: player.selectedSubtitle == nil) {
                    player.selectSubtitle(nil)
                }
                ForEach(player.subtitleOptions) { option in
                    ChoiceButton(title: "\(option.name)", isSelected: player.selectedSubtitle == option.id) {
                        player.selectSubtitle(option.id)
                    }
                }
            }
        }
    }
}
