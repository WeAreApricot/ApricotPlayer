import SwiftUI

struct SleepTimerView: View {
    @Environment(Player.self) private var player
    @State private var customMinutes = 20

    var body: some View {
        List {
            Section("Stanje") {
                LabeledContent("Časovnik spanja") { SleepTimerStatus() }
                if case .until(let date) = player.sleepTimer {
                    LabeledContent("Preostane") {
                        Text(timerInterval: .now...max(date, .now), countsDown: true)
                    }
                    Button("Podaljšaj za 5 minut", systemImage: "plus", action: extend)
                }
                Button("Izklopi časovnik", systemImage: "moon", action: turnOff)
                    .disabled(player.sleepTimer == .off)
            }
            Section("Ustavi po času") {
                ForEach([5, 10, 15, 30, 45, 60, 90], id: \.self) { minutes in
                    Button(minutesText(minutes)) { player.sleep(afterMinutes: minutes) }
                }
                Stepper(value: $customMinutes, in: 1...240) {
                    LabeledContent("Po meri", value: minutesText(customMinutes))
                }
                Button("Nastavi čas po meri", action: setCustom)
            }
            if !player.isLive {
                Section("Ustavi na mestu") {
                    ChoiceButton(title: "Konec vsebine", isSelected: player.sleepTimer == .endOfTrack, action: sleepAtEnd)
                    if player.currentChapter != nil {
                        ChoiceButton(title: "Konec poglavja", isSelected: isChapterSelected, action: player.sleepAtChapterEnd)
                    }
                }
            }
        }
        .navigationTitle("Časovnik spanja")
    }

    private var isChapterSelected: Bool {
        if case .endOfChapter = player.sleepTimer { true } else { false }
    }

    private func minutesText(_ minutes: Int) -> String {
        Duration.seconds(minutes * 60).formatted(.units(allowed: [.minutes], width: .wide))
    }

    private func extend() { player.extendSleep(byMinutes: 5) }
    private func turnOff() { player.setSleepTimer(.off) }
    private func setCustom() { player.sleep(afterMinutes: customMinutes) }
    private func sleepAtEnd() { player.setSleepTimer(.endOfTrack) }
}
