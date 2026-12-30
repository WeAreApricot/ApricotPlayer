import SwiftUI

/// Tracks of one long recording, as its CUE sheet lists them.
struct FolderSheetView: View {
    let location: FolderLocation
    @Environment(Player.self) private var player
    @Environment(Library.self) private var library
    @State private var tracks: [Track]?
    @State private var errorText: String?

    var body: some View {
        List {
            if let errorText {
                Section {
                    Text(errorText)
                    Button("Poskusi znova", systemImage: "arrow.clockwise") { Task { await load() } }
                }
            } else if let tracks {
                if tracks.isEmpty {
                    ContentUnavailableView(
                        "Zvoka tega albuma ni v mapi", systemImage: "music.note.list",
                        description: Text("Datoteka CUE našteva skladbe, njen zvok pa manjka ali je preimenovan.")
                    )
                } else {
                    Section { Button("Predvajaj vse", systemImage: "play.fill") { player.playAll(tracks) } }
                    Section("Skladbe") {
                        ForEach(tracks.enumerated(), id: \.element.id) { index, track in
                            TrackRow(track: track, context: tracks, index: index)
                        }
                    }
                }
            } else {
                ProgressView("Berem seznam skladb")
            }
        }
        .navigationTitle((location.name as NSString).deletingPathExtension)
        .task { if tracks == nil { await load() } }
    }

    private func load() async {
        do {
            let file = try await FolderStore.shared.open(location)
            tracks = try await FolderReader.sheet(location, in: file.scope ?? file.url)
            errorText = nil
        } catch {
            guard !Task.isCancelled else { return }
            errorText = error.localizedDescription
            library.announce(error.localizedDescription)
        }
    }
}
