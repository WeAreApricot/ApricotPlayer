import SwiftUI

struct PlayerActions: View {
    @Environment(Player.self) private var player
    @State private var bookmarkCount = 0

    var body: some View {
        @Bindable var player = player

        Section {
            if !player.isLive {
                RateControl(rate: $player.preferences.rate)
                Button("Dodaj zaznamek", systemImage: "bookmark", action: addBookmark)
                    .disabled(!player.canSeek)
                    .sensoryFeedback(.success, trigger: bookmarkCount)
            }
            NavigationLink(value: PlayerRoute.queue) {
                Label("Vrsta", systemImage: "list.bullet")
            }
            if !player.chapters.isEmpty {
                NavigationLink(value: PlayerRoute.chapters) {
                    Label("Poglavja", systemImage: "book")
                }
            }
            NavigationLink(value: PlayerRoute.sleepTimer) {
                Label {
                    LabeledContent("Časovnik spanja") { SleepTimerStatus() }
                } icon: {
                    Image(systemName: "moon.zzz")
                }
            }
            NavigationLink(value: PlayerRoute.options) {
                Label("Dodatne možnosti", systemImage: "slider.horizontal.3")
            }
        }
    }

    private func addBookmark() {
        player.addBookmark()
        bookmarkCount += 1
    }
}
