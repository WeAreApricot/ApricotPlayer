import SwiftUI

struct VaultRecordingsSection: View {
    let saved: VaultSavedTitle
    let model: VaultModel

    @Environment(Player.self) private var player
    @State private var isConfirmingDelete = false
    @State private var deleteError: String?

    var body: some View {
        let tracks = model.tracks(of: saved)
        Section {
            if tracks.count == 1, let track = tracks.first {
                TrackRow(track: track, playbackButton: true)
            } else {
                VaultTrackRows(tracks: tracks)
            }
        } header: {
            Text(tracks.count > 1 ? "Epizode" : "Posnetek")
        } footer: {
            if saved.skipped > 0 {
                Text("Posnetki v zapisu, ki ga iPhone ne podpira: \(saved.skipped)")
            }
        }
        Section {
            Button("Izbriši z naprave", systemImage: "trash", role: .destructive) {
                isConfirmingDelete = true
            }
            .disabled(isPlaying(tracks))
            .confirmationDialog("Izbrišem prenesene posnetke?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Izbriši", role: .destructive, action: delete)
            } message: {
                Text("Posnetki ne bodo več na voljo brez povezave. Še vedno jih lahko predvajaš prek spleta.")
            }
        } footer: {
            if let deleteError {
                Text(deleteError)
            } else if isPlaying(tracks) {
                Text("Naslova med predvajanjem ni mogoče izbrisati.")
            }
        }
    }

    private func isPlaying(_ tracks: [Track]) -> Bool {
        tracks.contains { $0.id == player.current?.id }
    }

    private func delete() {
        do {
            try model.delete(saved.title)
        } catch {
            deleteError = error.localizedDescription
        }
    }
}
