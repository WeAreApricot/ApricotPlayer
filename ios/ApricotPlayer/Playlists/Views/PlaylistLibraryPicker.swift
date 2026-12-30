import SwiftUI

/// Chooses several tracks. They are added in the order they were chosen.
struct PlaylistLibraryPicker: View {
    let add: ([Track]) -> Void
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @Environment(\.dismiss) private var dismiss
    @State private var source = PlaylistSource.all
    @State private var query = ""
    @State private var chosen: [Track] = []

    var body: some View {
        let tracks = source.tracks(library: library, downloads: downloads).filter { query.isEmpty || $0.matches(query) }
        let chosenIDs = Set(chosen.map(\.id))
        NavigationStack {
            List {
                Picker("Vir", selection: $source) {
                    ForEach(PlaylistSource.allCases) { Text($0.name).tag($0) }
                }
                if tracks.isEmpty {
                    if query.isEmpty {
                        ContentUnavailableView("Ni posnetkov", systemImage: "music.note",
                                               description: Text("Izberi drug vir ali najprej uvozi datoteke v knjižnico."))
                    } else {
                        ContentUnavailableView.search(text: query)
                    }
                } else {
                    Section(PlaylistText.tracks(tracks.count)) {
                        ForEach(tracks) { track in
                            PlaylistPickerRow(track: track, isChosen: chosenIDs.contains(track.id)) { toggle(track) }
                        }
                    }
                }
            }
            .navigationTitle("Dodaj iz knjižnice")
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $query, prompt: "Naslov ali avtor")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Dodaj", action: finish)
                        .disabled(chosen.isEmpty)
                        .accessibilityLabel(chosen.isEmpty ? "Dodaj" : "Dodaj \(PlaylistText.tracksObject(chosen.count))")
                }
            }
        }
    }

    private func toggle(_ track: Track) {
        if let index = chosen.firstIndex(where: { $0.id == track.id }) {
            chosen.remove(at: index)
        } else {
            chosen.append(track)
        }
    }

    private func finish() {
        add(chosen)
        dismiss()
    }
}
