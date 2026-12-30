import SwiftUI

struct LocalFileView: View {
    let track: Track
    @Environment(\.dismiss) private var dismiss
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @State private var name: String
    @State private var file: URL?

    init(track: Track) {
        self.track = track
        _name = State(initialValue: track.title)
    }

    private var title: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Naslov v knjižnici", text: $name)
                } footer: {
                    Text("Naslov se spremeni v knjižnici in vrsti. Ime datoteke in zaznamkov ostane enako.")
                }
                Section {
                    if let file {
                        LabeledContent("Ime datoteke", value: file.lastPathComponent)
                        ShareLink(item: file) { Label("Deli datoteko", systemImage: "square.and.arrow.up") }
                    } else {
                        Text("Datoteka ni dosegljiva za deljenje.")
                    }
                }
            }
            .navigationTitle("Podatki o datoteki")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Shrani") {
                        library.renameLocal(track, title: title)
                        player.queue.renameLocal(track, title: title)
                        if player.current?.id == track.id { player.updateNowPlaying() }
                        dismiss()
                    }
                    .disabled(title.isEmpty || title == track.title)
                }
            }
            .task {
                let url = Library.remap(track.url).resolvingSymlinksInPath()
                let root = URL.documentsDirectory.resolvingSymlinksInPath().pathComponents
                guard track.kind == .file, url.isFileURL, url.pathComponents.starts(with: root),
                      (try? url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) == true else { return }
                file = url
            }
        }
    }
}

extension Library {
    /// Lists that keep their own copies, such as smart lists, may still hold a title from before a rename.
    func latest(_ items: [Track]) -> [Track] {
        guard items.contains(where: { $0.kind == .file }) else { return items }
        let known = Dictionary(tracks.map { ($0.id, $0.title) }, uniquingKeysWith: { first, _ in first })
        return items.map { item in
            guard item.kind == .file, let title = known[item.id] else { return item }
            var copy = item
            copy.title = title
            return copy
        }
    }

    func renameLocal(_ track: Track, title: String) {
        guard track.kind == .file, !title.isEmpty else { return }
        func rename(_ list: inout [Track]) {
            for index in list.indices where list[index].id == track.id && list[index].kind == .file {
                list[index].title = title
            }
        }
        rename(&tracks)
        rename(&favorites)
        rename(&later)
        rename(&history)
        if last?.id == track.id && last?.kind == .file { last?.title = title }
        for index in playlists.indices { rename(&playlists[index].tracks) }
        for index in bookmarks.indices where bookmarks[index].track.id == track.id && bookmarks[index].track.kind == .file {
            bookmarks[index].track.title = title
        }
        flush()
    }
}
