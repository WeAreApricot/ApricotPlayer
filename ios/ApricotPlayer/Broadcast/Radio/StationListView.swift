import SwiftUI

struct StationListView: View {
    let list: RadioList
    @State private var store = RadioStore.shared
    @State private var model: StationListModel
    @State private var isFiltering = false
    @State private var isClearing = false
    @State private var errorMessage: String?

    init(list: RadioList) {
        self.list = list
        _model = State(initialValue: StationListModel(list: list, store: .shared))
    }

    var body: some View {
        ReturningList(rowIDs: model.rows.map(\.id)) { navigator in
            ForEach(model.rows) { row in
                StationRow(
                    row: row, isFavorite: store.isFavorite(row.station),
                    toggleFavorite: { toggleFavorite(row.station, navigator) },
                    showDetails: { navigator.open(.details(id: row.id), from: row.id) }
                )
                .accessibilityFocused(navigator.focus, equals: row.id)
            }
            LoadStateSection(phase: model.phase, isEmpty: model.rows.isEmpty, emptyText: emptyText, retry: model.reload)
            if model.hasMore, !model.rows.isEmpty {
                Button(model.isLoadingMore ? "Nalaganje …" : "Naloži več postaj", systemImage: "ellipsis.circle", action: loadMore)
            }
        } screen: { (destination: StationDestination) in
            if case .details(let id) = destination, let station = model.rows.first(where: { $0.id == id })?.station {
                StationDetailsView(station: station)
            }
        }
        .navigationTitle(list.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button("Filtri", systemImage: "line.3.horizontal.decrease.circle") { isFiltering = true }
                if list == .recent, !model.rows.isEmpty {
                    Button("Počisti zgodovino radia", systemImage: "trash") { isClearing = true }
                } else {
                    Button("Osveži", systemImage: "arrow.clockwise", action: refresh)
                }
            }
        }
        .refreshable { await model.reload() }
        .sheet(isPresented: $isFiltering) { RadioFiltersView(list: list, saved: refresh) }
        .alert("Počistim seznam nedavno predvajanih radijskih postaj?", isPresented: $isClearing) {
            Button("Počisti", role: .destructive, action: clearRecent)
            Button("Prekliči", role: .cancel) {}
        }
        .errorAlert($errorMessage)
        .recordsStations(model.rows)
        .task { await firstLoad() }
    }

    private var emptyText: LocalizedStringKey {
        switch list {
        case .favorites: "Ni priljubljenih postaj"
        case .recent: "Ni nedavno predvajanih postaj"
        default: "Ni najdenih postaj"
        }
    }

    private func firstLoad() async {
        // Favorites and history may have changed on the screen just closed.
        if list == .favorites || list == .recent { return await model.reload() }
        guard model.phase == .idle else { return }
        await model.loadIfNeeded()
        if case .search = list, model.phase == .loaded { announceCount() }
    }

    private func refresh() {
        Task {
            await model.reload()
            if model.phase == .loaded { announceCount() }
        }
    }

    private func announceCount() {
        BroadcastAnnouncement.post(String(localized: "Število postaj: \(model.rows.count)"))
    }

    private func loadMore() {
        Task {
            let count = await model.loadMore()
            if model.phase == .loaded { BroadcastAnnouncement.post(String(localized: "Dodane postaje: \(count)")) }
        }
    }

    private func toggleFavorite(_ station: Station, _ navigator: ListNavigator<StationDestination>) {
        do {
            let isAdded = try store.toggleFavorite(station)
            if list == .favorites, !isAdded {
                navigator.willRemove(station.id)
                model.remove(station)
            }
            BroadcastAnnouncement.post(isAdded ? String(localized: "Dodano med priljubljene postaje.") : String(localized: "Odstranjeno iz priljubljenih postaj."))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func clearRecent() {
        do {
            try store.clearRecent()
            BroadcastAnnouncement.post(String(localized: "Zgodovina radia je počiščena."))
            Task { await model.reload() }
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
