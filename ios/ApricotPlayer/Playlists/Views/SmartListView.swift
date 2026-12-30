import SwiftUI

/// The tracks a smart list chooses. They are chosen when it opens and on
/// request, never while VoiceOver reads the list.
struct SmartListView: View {
    let store: SmartListStore
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @State private var list: SmartList
    @State private var tracks: [Track]?
    @State private var query = ""
    @State private var editing: SmartList?
    @State private var sorting: ListSorting
    @AccessibilityFocusState private var focused: Track.ID?

    init(list: SmartList, store: SmartListStore) {
        self.store = store
        _list = State(initialValue: list)
        _sorting = State(initialValue: ListSorting(list: list.id.uuidString))
    }

    var body: some View {
        let all = sorting.sorted(library.latest(tracks ?? []), track: \.self)
        let rows = all.enumerated().filter { query.isEmpty || $0.element.matches(query) }
        ScrollViewReader { proxy in
            List {
                if tracks == nil {
                    ProgressView("Izbiram posnetke")
                } else if all.isEmpty {
                    Section {
                        Text("Noben posnetek ne ustreza pravilom.")
                        if !library.keepsHistory {
                            Text("Shranjevanje zgodovine je izklopljeno, zato se nova predvajanja ne štejejo.")
                                .foregroundStyle(.secondary)
                        }
                    }
                    TempoStatusSection(sorting: sorting, finished: measured)
                } else if rows.isEmpty {
                    ContentUnavailableView.search(text: query)
                } else {
                    PlaylistPlaySection(tracks: all)
                    TempoStatusSection(sorting: sorting, finished: measured)
                    Section(PlaylistText.summary(all)) {
                        ForEach(rows, id: \.element.id) { index, track in
                            TrackRow(track: track, context: all, index: index, tempo: sorting.rowTempo(track, row: track.id))
                                .accessibilityFocused($focused, equals: track.id)
                                .id(track.id)
                        }
                    }
                }
            }
            .onChange(of: sorting.moved) { _, moved in
                guard let id = moved?.id.base as? Track.ID else { return }
                proxy.scrollTo(id)
                focused = id
            }
        }
        .navigationTitle(list.name)
        .searchable(text: $query, prompt: "Naslov ali avtor")
        .refreshable { await refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                SortMenu(sorting: sorting) { sorting.select($0, finished: measured) }
                    .disabled(all.isEmpty)
                Button("Izberi znova", systemImage: "arrow.clockwise") { Task { await refreshAloud() } }
                Menu("Možnosti pametnega seznama", systemImage: "ellipsis.circle") {
                    Button("Shrani kot navaden seznam", systemImage: "music.note.list") { keep(all) }
                        .disabled(all.isEmpty)
                    if list.isBuiltIn {
                        Button("Ustvari svojega po tem zgledu", systemImage: "plus.square.on.square") { editing = list.copy() }
                    } else {
                        Button("Uredi pravila", systemImage: "slider.horizontal.3") { editing = list }
                    }
                }
            }
        }
        .task {
            // Coming back from a track must not choose again under the focus.
            if tracks == nil { await refresh() }
        }
        .sheet(item: $editing) { edited in
            SmartListEditor(list: edited, store: store) { saved in
                list = saved
                Task { await refresh() }
            }
        }
        .smartListMessage(store)
    }

    private func refresh() async {
        if list.usesEpisodes { await PodcastStore.shared.load() }
        let facts = SmartFacts(library: library, downloads: downloads, for: list)
        let chosen = list.select(from: facts)
        tracks = chosen
        sorting.needsTempo = list.usesTempo
        // A rule about the tempo can also fit files that are not in the list yet.
        sorting.refresh(chosen, measuring: list.usesTempo ? facts.tracks : nil, library: library, downloads: downloads)
    }

    private func refreshAloud() async {
        await refresh()
        library.announce(String(localized: "Izbrano: \(PlaylistText.tracks(tracks?.count ?? 0))"))
    }

    private func measured() {
        if list.usesTempo { Task { await refreshAloud() } } else { sorting.announceOrder() }
    }

    private func keep(_ tracks: [Track]) {
        do {
            let playlist = try library.playlists.create(named: library.playlists.freeName(list.name), tracks: tracks)
            library.announce(String(localized: "Ustvarjen seznam \(playlist.name)"))
        } catch {
            library.message = error.localizedDescription
        }
    }
}
