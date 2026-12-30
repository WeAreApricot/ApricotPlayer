import SwiftUI

/// Plays an entry of the queue by its number.
struct GoToEntryView: View {
    @Environment(Player.self) private var player
    @Environment(\.dismiss) private var dismiss
    @State private var number: Int?
    @FocusState private var isFieldFocused: Bool

    var body: some View {
        Form {
            Section {
                TextField("Številka posnetka", value: $number, format: .number)
                    .keyboardType(.numberPad)
                    .focused($isFieldFocused)
            } footer: {
                Text("Število posnetkov v vrsti: \(player.queue.entries.count)")
            }
            if let entry {
                Button("Predvajaj \(entry.track.title)", action: play)
            } else if number != nil {
                Text("Te številke v vrsti ni.")
            }
        }
        .navigationTitle("Skoči na mesto v vrsti")
        .onAppear { isFieldFocused = true }
    }

    private var entry: QueueEntry? {
        guard let number, player.queue.entries.indices.contains(number - 1) else { return nil }
        return player.queue.entries[number - 1]
    }

    private func play() {
        guard let number else { return }
        player.playEntry(number: number)
        dismiss()
    }
}
