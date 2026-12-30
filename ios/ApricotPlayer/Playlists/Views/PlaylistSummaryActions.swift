import SwiftUI

/// The same commands for the context menu and the VoiceOver actions.
struct PlaylistSummaryActions: View {
    let playlist: Playlist
    let canMove: Bool
    @Binding var export: PlaylistExport?
    let focus: AccessibilityFocusState<UUID?>.Binding
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player

    var body: some View {
        if !playlist.tracks.isEmpty {
            Button("Predvajaj vse", systemImage: "play") { player.playAll(playlist.tracks) }
            Button("Premešaj in predvajaj", systemImage: "shuffle") { player.playAll(playlist.tracks.shuffled()) }
        }
        if canMove, let index = library.playlists.firstIndex(where: { $0.id == playlist.id }) {
            ForEach(PlaylistMove.available(at: index, count: library.playlists.count)) { move in
                Button(move.title, systemImage: move.symbol) { perform(move) }
            }
        }
        Button("Podvoji", systemImage: "plus.square.on.square", action: duplicate)
        ForEach(PlaylistFormat.allCases) { format in
            Button("Izvozi kot \(format.title)", systemImage: "square.and.arrow.up") { write(format) }
        }
    }

    private func perform(_ move: PlaylistMove) {
        guard let index = library.playlists.move(playlist.id, move) else { return }
        focus.wrappedValue = playlist.id
        library.announce(PlaylistText.moved(to: index, of: library.playlists.count))
    }

    private func duplicate() {
        guard let copy = library.playlists.duplicate(playlist.id) else { return }
        library.announce(String(localized: "Ustvarjen seznam \(copy.name)"))
    }

    private func write(_ format: PlaylistFormat) {
        do {
            export = try PlaylistExport(playlist, as: format)
        } catch {
            library.message = String(localized: "Seznama ni mogoče izvoziti. \(error.localizedDescription)")
        }
    }
}
