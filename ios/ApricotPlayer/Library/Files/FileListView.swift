import SwiftUI

/// Imported files of one scope, with selection, folders and deletion.
struct FileListView: View {
    let scope: FileScope
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(ImportFlow.self) private var importer
    @Environment(Downloads.self) private var downloads
    @State private var sorting: ListSorting
    @State private var query = ""
    @State private var editMode = EditMode.inactive
    @State private var selection: Set<Track.ID> = []
    @State private var sheet: FilesSheet?
    @State private var deletion: FileDeletion?
    @State private var pushed: ScreenRoute<FilesDestination>?
    /// Said after a sheet closes, because the closing screen would interrupt it.
    @State private var pendingAnnouncement: String?
    @State private var memory = RowFocus()
    @AccessibilityFocusState private var focused: String?

    init(scope: FileScope) {
        self.scope = scope
        _sorting = State(initialValue: ListSorting(list: scope.sortingKey))
    }

    var body: some View {
        let tracks = shownTracks
        ScrollViewReader { proxy in
            List(selection: $selection) {
                if scope == .main, query.isEmpty, !editMode.isEditing {
                    importSection
                    FilesBrowseSection(focus: $focused, open: { open($0, from: $1) }, rename: { renameFolder($0) })
                }
                if tracks.isEmpty {
                    if query.isEmpty { emptyState } else { ContentUnavailableView.search(text: query) }
                } else {
                    if !editMode.isEditing {
                        Section {
                            Button("Predvajaj vse", systemImage: "play.fill") { player.playAll(tracks) }
                            Button("Premešaj", systemImage: "shuffle") { player.playAll(tracks.shuffled()) }
                            PreviewListButton(tracks: tracks)
                        }
                        TempoStatusSection(sorting: sorting, finished: sorting.announceOrder)
                    }
                    Section("Posnetki") {
                        ForEach(Array(tracks.enumerated()), id: \.element.id) { index, track in
                            row(track, tracks: tracks, index: index)
                        }
                    }
                }
            }
            .environment(\.editMode, $editMode)
            .onChange(of: sorting.moved) { _, moved in
                guard let id = moved?.id.base as? Track.ID else { return }
                proxy.scrollTo(id)
                focused = id
            }
            .sheet(item: $sheet, onDismiss: { sheetClosed(proxy) }) { content(of: $0) }
            .navigationDestination(item: $pushed) { route in
                FilesDestinationView(destination: route.destination)
                    .onDisappear { if pushed == nil { giveBack(proxy) } }
            }
            .confirmationDialog(
                deletion?.title ?? "", isPresented: $deletion.isPresent, titleVisibility: .visible, presenting: deletion
            ) { deletion in
                Button("Izbriši z iPhona", role: .destructive) { delete(deletion, proxy: proxy) }
                Button("Prekliči", role: .cancel) { giveBack(proxy) }
            } message: { Text($0.message) }
        }
        .onChange(of: foundTracks, initial: true) { _, tracks in
            sorting.refresh(tracks, library: library, downloads: downloads)
        }
        .navigationTitle(scope.title)
        .searchable(text: $query, prompt: "Naslov, izvajalec ali album")
        .toolbar { toolbar(tracks) }
        .task {
            guard scope == .main else { return }
            SharedFile.removeOldCopies()
            await library.readMissingTags()
        }
    }

    private var shownTracks: [Track] {
        scope.hasFixedOrder ? foundTracks : sorting.sorted(foundTracks, track: \.self)
    }

    private var foundTracks: [Track] {
        // A search on the first screen also finds files inside folders.
        let source = scope == .main && !query.isEmpty ? FileScope.all : scope
        return source.tracks(in: library.tracks).filter { query.isEmpty || $0.matchesFile(query) }
    }

    // MARK: Rows

    private var importSection: some View {
        Section {
            Button("Uvozi datoteke", systemImage: "doc.badge.plus") { importer.open(.media) }
            Button("Uvozi mapo", systemImage: "folder.badge.plus") { importer.open(.folder) }
        } footer: {
            Text("Uvoz kopira izbrane datoteke v ApricotPlayer. Izvirniki ostanejo na svojem mestu. Če jih ne želiš kopirati, odpri Mape brez kopiranja.")
        }
    }

    @ViewBuilder private var emptyState: some View {
        if scope != .main {
            ContentUnavailableView("Tukaj ni več posnetkov", systemImage: "folder")
        } else if library.tracks.isEmpty {
            ContentUnavailableView("Ni posnetkov", systemImage: "folder", description: Text("Uvozi datoteke ali dodaj mapo."))
        }
    }

    private func row(_ track: Track, tracks: [Track], index: Int) -> some View {
        // One container keeps the row's identity when editing starts and ends.
        VStack(alignment: .leading) {
            if editMode.isEditing {
                Text(track.title)
                if !track.subtitle.isEmpty {
                    Text(track.subtitle).font(.subheadline).foregroundStyle(.secondary)
                }
            } else {
                TrackRow(track: track, context: tracks, index: index, manage: { manage($0, track, in: tracks) },
                         tempo: scope.hasFixedOrder ? nil : sorting.rowTempo(track, row: track.id))
            }
        }
        .frame(minHeight: 44)
        .tag(track.id)
        .id(track.id)
        .accessibilityFocused($focused, equals: track.id)
    }

    // MARK: Toolbar

    @ToolbarContentBuilder private func toolbar(_ tracks: [Track]) -> some ToolbarContent {
        ToolbarItemGroup(placement: .primaryAction) {
            if editMode.isEditing {
                Button(selection.count == tracks.count ? "Počisti izbor" : "Izberi vse", systemImage: "checklist") {
                    selection = selection.count == tracks.count ? [] : Set(tracks.map(\.id))
                }
                Button("Končaj izbiranje", systemImage: "checkmark", action: stopSelecting)
            } else if !tracks.isEmpty {
                if !scope.hasFixedOrder {
                    SortMenu(sorting: sorting)
                }
                Button("Izberi", systemImage: "checkmark.circle") { editMode = .active }
            }
        }
        if editMode.isEditing {
            ToolbarItemGroup(placement: .bottomBar) {
                let chosen = tracks.filter { selection.contains($0.id) }
                FilesSelectionBar(
                    count: chosen.count, shared: Library.sharedFiles(chosen),
                    move: { askToMove(chosen, in: tracks) },
                    convert: { sheet = .convert(chosen) },
                    delete: { askToDelete(chosen, in: tracks) }
                )
            }
        }
    }

    private func stopSelecting() {
        let first = shownTracks.first { selection.contains($0.id) }?.id
        editMode = .inactive
        selection = []
        focused = first
    }

    // MARK: Commands

    private func manage(_ command: FileCommand, _ track: Track, in tracks: [Track]) {
        memory.leave(from: track.id, rows: tracks.map(\.id))
        switch command {
        case .select:
            selection = [track.id]
            editMode = .active
            focused = track.id
        case .move: sheet = .move([track.id])
        case .delete: deletion = FileDeletion([track], library: library)
        }
    }

    private func askToMove(_ chosen: [Track], in tracks: [Track]) {
        remember(chosen, in: tracks)
        sheet = .move(Set(chosen.map(\.id)))
    }

    private func askToDelete(_ chosen: [Track], in tracks: [Track]) {
        guard !chosen.isEmpty else { return }
        remember(chosen, in: tracks)
        deletion = FileDeletion(chosen, library: library)
    }

    private func remember(_ chosen: [Track], in tracks: [Track]) {
        guard let first = chosen.first else { return }
        // After several files the next file that stays is the nearest place.
        let ids = Set(chosen.map(\.id))
        memory.leave(from: first.id, rows: tracks.map(\.id).filter { $0 == first.id || !ids.contains($0) })
    }

    private func delete(_ deletion: FileDeletion, proxy: ScrollViewProxy) {
        let ids = Set(deletion.tracks.map(\.id))
        // The player has to let go of a file before it disappears.
        player.removeEntries(Set(player.queue.entries.filter { ids.contains($0.track.id) }.map(\.id)))
        let failed = library.deleteFiles(deletion.tracks)
        selection.subtract(ids)
        if editMode.isEditing { stopSelecting() }
        giveBack(proxy)
        if failed.isEmpty {
            library.announce(String(localized: "Izbrisano. Število posnetkov: \(ids.count)"))
        } else {
            library.message = String(localized: "Nekaterih datotek ni bilo mogoče izbrisati. Ostale so v knjižnici. Število: \(failed.count)")
        }
    }

    private func renameFolder(_ name: String) {
        memory.leave(from: FilesBrowseSection.rowID(folder: name), rows: [])
        sheet = .renameFolder(name)
    }

    // MARK: Screens and focus

    @ViewBuilder private func content(of sheet: FilesSheet) -> some View {
        switch sheet {
        case .move(let ids):
            MoveFilesView(ids: ids) { folder in
                pendingAnnouncement = folder.map { String(localized: "Premaknjeno v mapo \($0)") } ?? String(localized: "Odstranjeno iz mape")
                // Focus waits until the sheet has closed.
                editMode = .inactive
                selection = []
            }
        case .convert(let tracks):
            NavigationStack {
                ConverterView(tracks: tracks)
                    .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Zapri") { self.sheet = nil } } }
            }
        case .renameFolder(let name): RenameFolderView(folder: name)
        }
    }

    private func open(_ destination: FilesDestination, from row: String) {
        memory.leave(from: row, rows: FilesBrowseSection.rowIDs(library))
        pushed = ScreenRoute(destination: destination, origin: row)
    }

    private func sheetClosed(_ proxy: ScrollViewProxy) {
        giveBack(proxy)
        if let pendingAnnouncement { library.announce(pendingAnnouncement) }
        pendingAnnouncement = nil
    }

    private func giveBack(_ proxy: ScrollViewProxy) {
        let rows = (scope == .main ? FilesBrowseSection.rowIDs(library) : []) + shownTracks.map(\.id)
        guard let row = memory.comeBack(rows: rows), focused == nil || focused.map(rows.contains) == false else { return }
        proxy.scrollTo(row)
        focused = row
    }
}

extension Track {
    func matchesFile(_ text: String) -> Bool {
        matches(text) || tags?.album?.localizedStandardContains(text) == true || tags?.artist?.localizedStandardContains(text) == true
    }
}
