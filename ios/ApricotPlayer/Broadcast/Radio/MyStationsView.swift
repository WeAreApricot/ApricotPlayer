import SwiftUI

struct MyStationsView: View {
    @State private var store = RadioStore.shared
    @State private var isAdding = false
    @State private var deleting: Station?
    @State private var errorMessage: String?

    private var rows: [StationRowItem] { Station.rows(store.library.myStations) }

    var body: some View {
        ReturningList(rowIDs: rows.map(\.id)) { navigator in
            ForEach(rows) { row in
                StationRow(
                    row: row, isFavorite: store.isFavorite(row.station),
                    toggleFavorite: { toggleFavorite(row.station) },
                    showDetails: { navigator.open(.details(id: row.id), from: row.id) }
                )
                .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                    Button("Izbriši postajo", systemImage: "trash") {
                        navigator.willRemove(row.id)
                        deleting = row.station
                    }
                    .tint(.red)
                    Button("Uredi postajo", systemImage: "pencil") { navigator.present(.edit(id: row.id), from: row.id) }
                        .tint(.indigo)
                }
                .accessibilityFocused(navigator.focus, equals: row.id)
            }
            if rows.isEmpty {
                ContentUnavailableView {
                    Label("Lastnih postaj še nimaš", systemImage: "radio")
                } description: {
                    Text("Dodaj postajo z imenom in naslovom toka.")
                } actions: {
                    Button("Dodaj postajo") { isAdding = true }
                }
            }
        } screen: { (destination: MyStationsDestination) in
            switch destination {
            case .details(let id):
                if let station = station(id) { StationDetailsView(station: station) }
            case .edit(let id):
                StationEditor(station: station(id))
            }
        }
        .navigationTitle("Moje postaje")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Dodaj postajo", systemImage: "plus") { isAdding = true }
            }
        }
        .sheet(isPresented: $isAdding) { StationEditor(station: nil) }
        .alert("Izbris postaje", item: $deleting) { station in
            Button("Izbriši", role: .destructive) { delete(station) }
            Button("Prekliči", role: .cancel) {}
        } message: { station in
            Text("Izbrišem \(station.name) iz Mojih postaj?")
        }
        .errorAlert($errorMessage)
        .recordsStations(rows)
    }

    private func station(_ id: String) -> Station? {
        store.library.myStations.first { $0.id == id }
    }

    private func toggleFavorite(_ station: Station) {
        do {
            let isAdded = try store.toggleFavorite(station)
            BroadcastAnnouncement.post(isAdded ? String(localized: "Dodano med priljubljene postaje.") : String(localized: "Odstranjeno iz priljubljenih postaj."))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func delete(_ station: Station) {
        do {
            try store.deleteStation(station)
            BroadcastAnnouncement.post(String(localized: "Postaja je izbrisana."))
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
