import Foundation
import Observation

/// One station screen. An answer to an older request never replaces a newer one.
@MainActor @Observable
final class StationListModel {
    let list: RadioList
    private(set) var rows: [StationRowItem] = []
    private(set) var phase = LoadPhase.idle
    private(set) var hasMore = false
    private(set) var isLoadingMore = false

    @ObservationIgnored private let store: RadioStore
    @ObservationIgnored private var stations: [Station] = []
    @ObservationIgnored private var offset = 0
    @ObservationIgnored private var generation = 0

    init(list: RadioList, store: RadioStore) {
        self.list = list
        self.store = store
    }

    func loadIfNeeded() async {
        if phase == .idle { await reload() }
    }

    /// Reads the list again. The old rows stay until the new ones arrive.
    func reload() async {
        generation += 1
        let current = generation
        isLoadingMore = false
        switch list {
        case .favorites: showPersonal(store.library.favorites)
        case .recent: showPersonal(store.library.recent)
        default:
            phase = .loading
            await read(from: 0, keeping: [], generation: current)
        }
    }

    /// Reads the next page and returns how many stations it added.
    func loadMore() async -> Int {
        guard hasMore, !isLoadingMore, phase != .loading else { return 0 }
        isLoadingMore = true
        let before = rows.count
        let current = generation
        await read(from: offset, keeping: stations, generation: current)
        guard current == generation else { return 0 }
        isLoadingMore = false
        return rows.count - before
    }

    /// Takes a removed favorite off the screen.
    func remove(_ station: Station) {
        stations.removeAll { $0.id == station.id }
        rows = Station.rows(stations)
    }

    private func showPersonal(_ saved: [Station]) {
        let filters = store.filters(for: list)
        stations = saved.filter { $0.isCustom || filters.matches($0) }
        rows = Station.rows(stations)
        hasMore = false
        phase = .loaded
    }

    private func read(from start: Int, keeping old: [Station], generation current: Int) async {
        let (category, search): (RadioCategory, String) = switch list {
        case .category(let category): (category, "")
        case .search(let text): (.all, text)
        case .favorites, .recent: (.all, "")
        }
        var next = start
        var known = Set(old.map(\.id))
        var found = old
        do {
            // A page the filters emptied is followed by the next one, within reason.
            for _ in 0..<8 {
                let page = try await store.client.stations(
                    category, search: search, global: store.library.globalFilters, local: store.filters(for: list), offset: next)
                guard current == generation else { return }
                next += page.received
                found += page.stations.filter { known.insert($0.id).inserted }
                hasMore = page.hasMore
                if found.count > old.count || !page.hasMore { break }
            }
            stations = found
            rows = Station.rows(found)
            offset = next
            phase = .loaded
        } catch {
            guard current == generation else { return }
            phase = error is CancellationError ? (rows.isEmpty ? .idle : .loaded) : .failed(error.localizedDescription)
        }
    }
}
