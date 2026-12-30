import SwiftUI

/// One playlist with its editor. Every change is saved at once and can be undone.
struct PlaylistView: View {
    let id: Playlist.ID
    @Environment(Library.self) private var library
    @State private var editor: PlaylistEditor
    @State private var editMode = EditMode.inactive
    @State private var selection: Set<UUID> = []
    @State private var query = ""
    @State private var sheet: PlaylistSheet?
    @State private var export: PlaylistExport?
    /// Said after a sheet closes, because the closing screen would interrupt it.
    @State private var pendingAnnouncement: String?
    @State private var isImporting = false
    @State private var isReading = false
    @AccessibilityFocusState private var focus: PlaylistFocus?

    init(playlist: Playlist) {
        id = playlist.id
        _editor = State(initialValue: PlaylistEditor(tracks: playlist.tracks))
    }

    var body: some View {
        let playlist = library.playlists[playlist: id]
        let rows = editor.rows(matching: query)
        let tracks = editor.tracks
        List(selection: $selection) {
            if tracks.isEmpty {
                PlaylistEmptySection(isDeleted: playlist == nil, focus: $focus) { sheet = .library }
            } else if rows.isEmpty {
                ContentUnavailableView.search(text: query)
            } else {
                if !editMode.isEditing {
                    PlaylistPlaySection(tracks: tracks)
                }
                Section {
                    ForEach(rows) { row in
                        PlaylistEntryRow(
                            row: row, tracks: tracks, isEditing: editMode.isEditing, canMove: query.isEmpty,
                            focus: $focus, move: { move(row.id, $0) }, remove: { remove([row.id]) }
                        )
                    }
                    .onMove(perform: query.isEmpty ? { source, target in edit { $0.move(from: source, to: target) } } : nil)
                } header: {
                    Text(PlaylistText.summary(tracks))
                }
            }
        }
        .environment(\.editMode, $editMode)
        .navigationTitle(playlist?.name ?? "Izbrisan seznam")
        .searchable(text: $query, prompt: "Naslov ali avtor")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                if editMode.isEditing {
                    Button("Končaj urejanje", systemImage: "checkmark", action: stopEditing)
                } else if playlist != nil {
                    Menu("Dodaj posnetke", systemImage: "plus") {
                        Button("Iz knjižnice", systemImage: "books.vertical") { sheet = .library }
                        Button("S povezave", systemImage: "link") { sheet = .link }
                        Button("Iz datoteke seznama", systemImage: "square.and.arrow.down") { isImporting = true }
                    }
                    .disabled(isReading)
                    PlaylistMenu(editor: editor, sort: sort, undo: undo, select: { editMode = .active },
                                 rename: { sheet = .name }, export: write)
                }
            }
            if editMode.isEditing {
                ToolbarItemGroup(placement: .bottomBar) {
                    PlaylistSelectionBar(count: selection.count, canMove: query.isEmpty, move: moveSelection) {
                        remove(selection)
                    }
                }
            }
        }
        .onChange(of: playlist?.tracks) { _, tracks in
            editor.reconcile(with: tracks ?? [])
            selection.formIntersection(editor.entries.map(\.id))
        }
        .sheet(item: $sheet, onDismiss: announcePending) { sheet in
            switch sheet {
            case .library: PlaylistLibraryPicker(add: add)
            case .link: PlaylistLinkView { add([$0]) }
            case .name:
                if let playlist {
                    PlaylistNameView(naming: .rename(playlist)) { name throws(PlaylistNameError) in
                        try library.playlists.rename(id, to: name)
                    }
                }
            }
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: PlaylistFormat.importTypes, onCompletion: receive)
        .playlistExporter($export)
    }

    /// Changes the entries, saves them and moves VoiceOver where the edit sends it.
    private func edit(_ change: (inout PlaylistEditor) -> Void) {
        change(&editor)
        library.playlists.setTracks(editor.tracks, of: id)
    }

    private func move(_ entry: UUID, _ move: PlaylistMove) {
        var index: Int?
        edit { index = $0.move(entry, move) }
        guard let index else { return }
        focus = editor.focus
        library.announce(PlaylistText.moved(to: index, of: editor.entries.count))
    }

    private func moveSelection(_ move: PlaylistMove) {
        edit { $0.move(selection, move) }
        library.announce("Premaknjeno: \(PlaylistText.tracks(selection.count))")
    }

    private func remove(_ ids: Set<UUID>) {
        edit { $0.remove(ids) }
        selection.subtract(ids)
        if editor.entries.isEmpty { editMode = .inactive }
        focus = editor.focus
        library.announce("Odstranjeno s seznama: \(PlaylistText.tracks(ids.count))")
    }

    private func add(_ tracks: [Track]) {
        edit { $0.append(tracks) }
        pendingAnnouncement = "Dodano na seznam: \(PlaylistText.tracks(tracks.count))"
    }

    private func announcePending() {
        if let pendingAnnouncement { library.announce(pendingAnnouncement) }
        pendingAnnouncement = nil
    }

    private func sort(_ arrangement: PlaylistArrangement) {
        edit { editor in
            switch arrangement {
            case .order(let order): editor.sort(by: order)
            case .reversed: editor.reverse()
            case .shuffled:
                var generator = SystemRandomNumberGenerator()
                editor.shuffle(using: &generator)
            }
        }
        library.announce("Razvrščeno: \(arrangement.title)")
    }

    private func undo() {
        edit { $0.undo() }
        library.announce("Zadnja sprememba je razveljavljena")
    }

    private func stopEditing() {
        editMode = .inactive
        selection = []
    }

    private func write(_ format: PlaylistFormat) {
        guard let playlist = library.playlists[playlist: id] else { return }
        do {
            export = try PlaylistExport(playlist, as: format)
        } catch {
            library.message = "Seznama ni mogoče izvoziti. \(error.localizedDescription)"
        }
    }

    private func receive(_ result: Result<URL, any Error>) {
        switch result {
        case .success(let url):
            isReading = true
            Task {
                await read(url)
                isReading = false
            }
        case .failure(let error): library.message = error.localizedDescription
        }
    }

    private func read(_ url: URL) async {
        do {
            let file = try await PlaylistImport.read(url, known: library.allTracks)
            edit { $0.append(file.tracks) }
            library.message = file.report
        } catch {
            library.message = error.localizedDescription
        }
    }
}
