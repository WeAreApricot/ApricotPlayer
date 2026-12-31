import SwiftUI

struct GoToPercentView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var percent = 0

    var body: some View {
        Form {
            Section {
                Stepper(value: $percent, in: 0...100) {
                    LabeledContent("Odstotek", value: PlaybackVolume.text(percent))
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Odstotek")
                .accessibilityValue(PlaybackVolume.text(percent))
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: change(by: 1)
                    case .decrement: change(by: -1)
                    @unknown default: break
                    }
                }
                .accessibilityAction(named: "Povečaj za 10 odstotkov") { change(by: 10) }
                .accessibilityAction(named: "Zmanjšaj za 10 odstotkov") { change(by: -10) }
            } footer: {
                if player.shownChapter == nil {
                    Text("Celotna dolžina je \(PlaybackTime.spoken(player.duration ?? 0)).")
                } else {
                    Text("Dolžina poglavja je \(PlaybackTime.spoken(player.shownDuration ?? 0)).")
                }
            }
            Button("Skoči na \(PlaybackTime.spoken(target))", action: jump)
                .disabled(!player.canSeek)
        }
        .navigationTitle("Skoči na odstotek")
        .onAppear { percent = player.percent }
    }

    private var target: Double { (player.shownDuration ?? 0) * Double(percent) / 100 }

    private func change(by amount: Int) { percent = min(max(percent + amount, 0), 100) }

    private func jump() {
        player.seek(toPercent: percent)
        dismiss()
    }
}
