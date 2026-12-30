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

    init(list: SmartList, store: SmartListStore) {
        self.store = store
        _list = State(initialValue: list)
    }

    var body: some View {
        let all = library.latest(tracks ?? [])
        let rows = all.enumerated().filter { query.isEmpty || $0.element.matches(query) }
        List {
            if tracks != nil, all.isEmpty {
                Section {
                    Text("Noben posnetek ne ustreza pravilom.")
                    if !library.keepsHistory {
                        Text("Shranjevanje zgodovine je izklopljeno, zato se nova predvajanja ne štejejo.")
                            .foregroundStyle(.secondary)
                    }
                }
            } else if tracks != nil, rows.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if !all.isEmpty {
                PlaylistPlaySection(tracks: all)
                Section(PlaylistText.summary(all)) {
                    ForEach(rows, id: \.element.id) { index, track in
                        TrackRow(track: track, context: all, index: index)
                    }
                }
            }
        }
        .navigationTitle(list.name)
        .searchable(text: $query, prompt: "Naslov ali avtor")
        .refreshable { refresh() }
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button("Izberi znova", systemImage: "arrow.clockwise", action: refreshAloud)
                Menu("Možnosti pametnega seznama", systemImage: "ellipsis.circle") {
                    Button("Shrani kot navaden seznam", systemImage: "music.note.list", action: keep)
                        .disabled(all.isEmpty)
                    if list.isBuiltIn {
                        Button("Ustvari svojega po tem zgledu", systemImage: "plus.square.on.square") { editing = list.copy() }
                    } else {
                        Button("Uredi pravila", systemImage: "slider.horizontal.3") { editing = list }
                    }
                }
            }
        }
        .onAppear {
            // Coming back from a track must not choose again under the focus.
            if tracks == nil { refresh() }
        }
        .sheet(item: $editing) { edited in
            SmartListEditor(list: edited, store: store) { saved in
                list = saved
                refresh()
            }
        }
        .smartListMessage(store)
    }

    private func refresh() {
        tracks = list.select(from: SmartFacts(library: library, downloads: downloads))
    }

    private func refreshAloud() {
        refresh()
        library.announce("Izbrano: \(PlaylistText.tracks(tracks?.count ?? 0))")
    }

    private func keep() {
        do {
            let playlist = try library.playlists.create(named: library.playlists.freeName(list.name), tracks: library.latest(tracks ?? []))
            library.announce("Ustvarjen seznam \(playlist.name)")
        } catch {
            library.message = error.localizedDescription
        }
    }
}
