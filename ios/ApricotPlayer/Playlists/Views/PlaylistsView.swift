import SwiftUI

/// All playlists. Every change is saved at once.
struct PlaylistsView: View {
    @Environment(Library.self) private var library
    @State private var opened: Playlist?
    @State private var origin: ReturnTarget<UUID>?
    @State private var naming: PlaylistNaming?
    @State private var deleting: Playlist?
    @State private var export: PlaylistExport?
    @State private var isImporting = false
    @State private var isReading = false
    @State private var query = ""
    @AccessibilityFocusState private var focus: UUID?

    var body: some View {
        playlistList
        .navigationTitle("Seznami predvajanja")
        .searchable(text: $query, prompt: "Ime seznama ali posnetka")
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Uvozi sezname", systemImage: "square.and.arrow.down") { isImporting = true }
                    .disabled(isReading)
                Button("Nov seznam", systemImage: "plus") { naming = .create }
            }
        }
        .navigationDestination(item: $opened) { PlaylistView(playlist: $0) }
        .onChange(of: opened) { _, playlist in
            if playlist == nil { comeBack() }
        }
        .sheet(item: $naming, onDismiss: comeBack) { naming in
            PlaylistNameView(naming: naming) { name throws(PlaylistNameError) in try save(name, for: naming) }
        }
        .alert("Izbrišem seznam?", item: $deleting) { playlist in
            Button("Izbriši", role: .destructive) { delete(playlist) }
            Button("Prekliči", role: .cancel) {}
        } message: { playlist in
            Text("Seznam \(playlist.name) bo izbrisan. Posnetki ostanejo v knjižnici.")
        }
        .fileImporter(isPresented: $isImporting, allowedContentTypes: PlaylistFormat.importTypes,
                      allowsMultipleSelection: true, onCompletion: receive)
        .playlistExporter($export)
    }

    @ViewBuilder private var playlistList: some View {
        let playlists = visible
        List {
            ForEach(playlists) { playlist in
                PlaylistSummaryRow(
                    playlist: playlist, canMove: query.isEmpty,
                    open: { open(playlist) }, rename: { leave(playlist.id); naming = .rename(playlist) },
                    delete: { deleting = playlist }, export: $export, focus: $focus
                )
            }
            .onMove { from, to in move(from: from, to: to) }
            .moveDisabled(!query.isEmpty)
        }
        .overlay {
            if playlists.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView {
                        Label("Ni seznamov", systemImage: "music.note.list")
                    } description: {
                        Text("Ustvari prvi seznam ali uvozi datoteko M3U, PLS, XSPF, ASX, CUE ali JSON.")
                    } actions: {
                        Button("Nov seznam") { naming = .create }
                    }
                } else {
                    ContentUnavailableView.search(text: query)
                }
            }
        }
    }

    private var visible: [Playlist] {
        query.isEmpty ? library.playlists : library.playlists.filter { playlist in
            playlist.name.localizedStandardContains(query) || playlist.tracks.contains { $0.matches(query) }
        }
    }

    private func open(_ playlist: Playlist) {
        leave(playlist.id)
        opened = playlist
    }

    private func leave(_ id: UUID) {
        origin = ReturnTarget(source: id, order: visible.map(\.id))
    }

    /// Returns VoiceOver to the row that opened a screen, unless the system already did.
    private func comeBack() {
        guard let target = origin else { return }
        origin = nil
        if focus == nil { focus = target.resolve(in: visible.map(\.id)) }
    }

    private func save(_ name: String, for naming: PlaylistNaming) throws(PlaylistNameError) {
        switch naming {
        case .create:
            let playlist = try library.playlists.create(named: name)
            query = ""
            leave(playlist.id)
        case .rename(let playlist):
            try library.playlists.rename(playlist.id, to: name)
        }
    }

    private func delete(_ playlist: Playlist) {
        let target = ReturnTarget(source: playlist.id, order: visible.map(\.id))
        library.playlists.removeAll { $0.id == playlist.id }
        focus = target.resolve(in: visible.map(\.id))
    }

    private func move(from source: IndexSet, to destination: Int) {
        library.playlists.move(fromOffsets: source, toOffset: destination)
    }

    private func receive(_ result: Result<[URL], any Error>) {
        switch result {
        case .success(let urls):
            isReading = true
            Task {
                await read(urls)
                isReading = false
            }
        case .failure(let error): library.message = error.localizedDescription
        }
    }

    private func read(_ urls: [URL]) async {
        var reports: [String] = []
        for url in urls {
            do {
                let file = try await PlaylistImport.read(url, known: library.allTracks)
                guard !file.tracks.isEmpty else {
                    reports.append(String(localized: "\(url.lastPathComponent): seznam ni bil ustvarjen. \(file.report)"))
                    continue
                }
                let playlist = try library.playlists.create(named: library.playlists.freeName(file.title), tracks: file.tracks)
                reports.append("\(playlist.name): \(file.report)")
            } catch {
                reports.append("\(url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        library.message = reports.joined(separator: "\n\n")
    }
}
