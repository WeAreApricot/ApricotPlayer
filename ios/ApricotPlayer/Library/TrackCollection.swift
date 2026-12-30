import SwiftUI

struct TrackCollection: View {
    let source: Destination
    @Environment(Library.self) private var library
    @Environment(ImportFlow.self) private var importer
    @Environment(Player.self) private var player
    @State private var query = ""
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var historyOrder: [String] = []
    @State private var alphabetical = false
    @State private var confirmClear = false
    @AccessibilityFocusState private var focused: String?

    private var tracks: [Track] {
        let list: [Track]
        switch source {
        case .history:
            if voiceOver && !historyOrder.isEmpty {
                let current = Dictionary(library.history.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
                list = historyOrder.compactMap { current[$0] }
            } else { list = library.history }
        case .favorites: list = library.favorites
        case .later: list = library.later
        case .unfinished: list = library.allTracks.filter { !($0.isLive) && (library.positions[$0.id] ?? 0) > 0 }
        default: list = library.tracks
        }
        let filtered = list.filter { query.isEmpty || $0.matches(query) }
        return alphabetical ? filtered.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending } : filtered
    }

    var body: some View {
        let items = tracks
        List {
            if source == .files {
                Section {
                    Button("Uvozi datoteke", systemImage: "doc.badge.plus") { importer.open(.media) }
                    Button("Uvozi mapo", systemImage: "folder.badge.plus") { importer.open(.folder) }
                } footer: {
                    Text("Izbrane datoteke se kopirajo v ApricotPlayer. Izvirniki ostanejo na svojem mestu.")
                }
            }
            if items.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("Ni posnetkov", systemImage: source.symbol)
                } else { ContentUnavailableView.search(text: query) }
            } else {
                Section {
                    Button("Predvajaj vse", systemImage: "play.fill") { player.playAll(items) }
                    Button("Premešaj", systemImage: "shuffle") { player.playAll(items.shuffled()) }
                }
                Section {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, context: items, index: index)
                            .accessibilityFocused($focused, equals: track.id)
                            .swipeActions {
                                Button("Odstrani", systemImage: "minus.circle", role: .destructive) {
                                    remove(track, from: items)
                                }
                            }
                    }
                }
            }
        }
        .navigationTitle(Text(source.name))
        .onAppear { if source == .history { historyOrder = library.history.map(\.id) } }
        .searchable(text: $query)
        .toolbar {
            Button("Razvrsti po naslovu", systemImage: alphabetical ? "checkmark.circle" : "arrow.up.arrow.down") {
                alphabetical.toggle()
            }
            .accessibilityValue(alphabetical ? "Po naslovu" : "Izvirni vrstni red")
            if source == .history && !library.history.isEmpty {
                Button("Počisti zgodovino", systemImage: "trash") { confirmClear = true }
                    .confirmationDialog("Počistim zgodovino poslušanja?", isPresented: $confirmClear) {
                        Button("Počisti zgodovino", role: .destructive) { library.clearHistory() }
                    }
            }
        }
    }

    private func remove(_ track: Track, from items: [Track]) {
        let target = ReturnTarget(source: track.id, order: items.map(\.id))
        switch source {
        case .favorites: library.toggleFavorite(track)
        case .later: library.toggleLater(track)
        case .history: library.history.removeAll { $0.id == track.id }
        case .unfinished: library.positions[track.id] = nil
        default: library.tracks.removeAll { $0.id == track.id }
        }
        focused = target.resolve(in: tracks.map(\.id))
    }
}

extension Track {
    func matches(_ text: String) -> Bool {
        title.localizedStandardContains(text) || subtitle.localizedStandardContains(text)
    }
}
