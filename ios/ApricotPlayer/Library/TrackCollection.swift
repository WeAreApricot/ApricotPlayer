import SwiftUI

struct TrackCollection: View {
    let source: Destination
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @State private var query = ""
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @State private var historyOrder: [String] = []
    @Environment(Downloads.self) private var downloads
    @State private var sorting: ListSorting
    @State private var confirmClear = false
    @AccessibilityFocusState private var focused: String?

    init(source: Destination) {
        self.source = source
        _sorting = State(initialValue: ListSorting(list: source.rawValue))
    }

    /// The history and unfinished recordings are already in the order of listening.
    private var orders: [ListOrder] {
        source == .favorites || source == .later ? ListOrder.allCases : ListOrder.allCases.filter { !$0.isByDate }
    }

    /// Every track in the order the listener sees and hears.
    private var tracks: [Track] {
        sorting.sorted(storedTracks, track: \.self).filter { query.isEmpty || $0.matches(query) }
    }

    private var storedTracks: [Track] {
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
        return list
    }

    var body: some View {
        let items = tracks
        ScrollViewReader { proxy in List {
            if items.isEmpty {
                if query.isEmpty {
                    ContentUnavailableView("Ni posnetkov", systemImage: source.symbol)
                } else { ContentUnavailableView.search(text: query) }
            } else {
                Section {
                    Button("Predvajaj vse", systemImage: "play.fill") { player.playAll(items) }
                    Button("Premešaj", systemImage: "shuffle") { player.playAll(items.shuffled()) }
                    PreviewListButton(tracks: items)
                }
                TempoStatusSection(sorting: sorting, finished: sorting.announceOrder)
                Section {
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, track in
                        TrackRow(track: track, context: items, index: index, tempo: sorting.rowTempo(track, row: track.id))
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
        .onChange(of: sorting.moved) { _, moved in
            guard let id = moved?.id.base as? Track.ID else { return }
            proxy.scrollTo(id)
            focused = id
        } }
        .onChange(of: storedTracks, initial: true) { _, tracks in
            sorting.refresh(tracks, library: library, downloads: downloads)
        }
        .navigationTitle(Text(source.name))
        .onAppear { if source == .history { historyOrder = library.history.map(\.id) } }
        .searchable(text: $query)
        .toolbar {
            SortMenu(sorting: sorting, choices: orders)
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
