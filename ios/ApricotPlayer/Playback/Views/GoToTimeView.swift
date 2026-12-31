import SwiftUI

struct GoToTimeView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var hours = 0
    @State private var minutes = 0
    @State private var seconds = 0

    var body: some View {
        Form {
            Section {
                if length >= 3600 {
                    Picker("Ure", selection: $hours) {
                        ForEach(0...Int(length / 3600), id: \.self) { Text($0, format: .number) }
                    }
                }
                Picker("Minute", selection: $minutes) {
                    ForEach(0..<60, id: \.self) { Text($0, format: .number) }
                }
                Picker("Sekunde", selection: $seconds) {
                    ForEach(0..<60, id: \.self) { Text($0, format: .number) }
                }
            } footer: {
                if player.shownChapter == nil {
                    Text("Celotna dolžina je \(PlaybackTime.spoken(length)).")
                } else {
                    Text("Dolžina poglavja je \(PlaybackTime.spoken(length)).")
                }
            }
            Button("Skoči na \(PlaybackTime.spoken(target))", action: jump)
                .disabled(!player.canSeek || target > length)
        }
        .navigationTitle("Skoči na čas")
        .onAppear(perform: showPosition)
    }

    private var length: Double { player.shownDuration ?? 0 }
    private var target: Double { Double(hours * 3600 + minutes * 60 + seconds) }

    private func showPosition() {
        let position = Int(player.shownElapsed)
        hours = position / 3600
        minutes = position / 60 % 60
        seconds = position % 60
    }

    private func jump() {
        player.seekShown(to: target)
        dismiss()
    }
}
