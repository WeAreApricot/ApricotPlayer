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
            if tracks.count == 1, let track = tracks.first, saved.title.category == .movies || saved.recordings.first?.member == "" {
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
            .confirmationDialog("Izbrišem prenesene posnetke?", isPresented: $isConfirmingDelete, titleVisibility: .visible) {
                Button("Izbriši", role: .destructive, action: delete)
            } message: {
                Text("Posnetki ne bodo več na voljo brez povezave. Še vedno jih lahko predvajaš prek spleta.")
            }
        } footer: {
            if let deleteError {
                Text(deleteError)
            }
        }
    }

    private func delete() {
        do {
            let ids = Set(model.tracks(of: saved).map(\.id))
            if let current = player.current, ids.contains(current.id) { player.pause() }
            player.removeEntries(Set(player.queue.entries.filter { ids.contains($0.track.id) }.map(\.id)))
            try model.delete(saved.title)
        } catch {
            deleteError = error.localizedDescription
        }
    }
}
