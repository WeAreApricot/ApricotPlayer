import SwiftUI

/// Short answers for the actions rotor, the list of options and the keyboard. Each speaks once and leaves focus where it is.
struct AnnouncementActions: View {
    @Environment(Player.self) private var player

    var body: some View {
        Button("Povej pretečeni čas", action: player.announceElapsed)
        Button("Povej preostali čas", action: player.announceRemaining)
        Button("Povej naslov", action: player.announceTitle)
    }
}
