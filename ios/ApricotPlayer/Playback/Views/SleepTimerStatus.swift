import SwiftUI

struct SleepTimerStatus: View {
    @Environment(Player.self) private var player

    var body: some View {
        switch player.sleepTimer {
        case .off: Text("Izklopljen")
        case .until(let date): Text("Do \(date, format: .dateTime.hour().minute())")
        case .endOfTrack: Text("Konec vsebine")
        case .endOfChapter: Text("Konec poglavja")
        }
    }
}
