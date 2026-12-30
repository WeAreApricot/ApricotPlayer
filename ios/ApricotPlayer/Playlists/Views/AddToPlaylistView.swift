import SwiftUI

/// Adds one track to a playlist. Presented as a sheet; closes itself when done.
struct AddToPlaylistView: View {
    let track: Track
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var isNaming = false
    @State private var result: String?

    var body: some View {
        NavigationStack {
            List {
                Section {
                    Button("Nov seznam", systemImage: "plus") { isNaming = true }
                } header: {
                    Text(track.title)
                }
                if !library.playlists.isEmpty {
                    Section("Obstoječi seznami") {
                        ForEach(library.playlists) { playlist in
                            AddToPlaylistRow(playlist: playlist, count: playlist.tracks.count { $0.id == track.id }) {
                                add(to: playlist)
                            }
                        }
                    }
                }
            }
            .navigationTitle("Dodaj na seznam")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči") { dismiss() }
                }
            }
            .sheet(isPresented: $isNaming, onDismiss: { if result != nil { dismiss() } }) {
                PlaylistNameView(naming: .create) { name throws(PlaylistNameError) in try create(name) }
            }
        }
        // Said after closing, because the closing screen would interrupt it.
        .onDisappear {
            if let result { library.announce(result) }
        }
    }

    private func add(to playlist: Playlist) {
        library.playlists.append([track], to: playlist.id)
        result = String(localized: "Dodano na seznam \(playlist.name)")
        dismiss()
    }

    private func create(_ name: String) throws(PlaylistNameError) {
        let playlist = try library.playlists.create(named: name, tracks: [track])
        result = String(localized: "Dodano na nov seznam \(playlist.name)")
    }
}
