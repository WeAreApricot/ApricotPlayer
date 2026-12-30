import SwiftUI

/// The sources of IPTV.
struct IPTVView: View {
    @State private var store = IPTVStore.shared
    @State private var isAdding = false
    @State private var removing: IPTVSource?
    @State private var refreshing: Set<String> = []
    @State private var errorMessage: String?

    var body: some View {
        ReturningList(rowIDs: SavedChannels.allCases.map(\.rawValue) + store.sources.map(\.id)) { navigator in
            if let message = store.message {
                Section { Label(message, systemImage: "exclamationmark.triangle") }
            }
            if !store.sources.isEmpty {
                Section {
                    ForEach(SavedChannels.allCases, id: \.self) { list in
                        OpenRow(title: list.title, symbol: list.symbol) { navigator.open(.saved(list), from: list.rawValue) }
                            .accessibilityFocused(navigator.focus, equals: list.rawValue)
                    }
                }
            }
            ForEach(store.sources) { source in
                OpenRow(title: source.name, symbol: "tv", detail: detail(source)) { navigator.open(.open(source), from: source.id) }
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        Button("Osveži seznam predvajanja", systemImage: "arrow.clockwise") { refresh(source) }.tint(.blue)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Odstrani vir", systemImage: "trash") {
                            navigator.willRemove(source.id)
                            removing = source
                        }
                        .tint(.red)
                        Button("Uredi vir", systemImage: "pencil") { navigator.present(.edit(source), from: source.id) }.tint(.indigo)
                    }
                    .accessibilityFocused(navigator.focus, equals: source.id)
            }
            if store.sources.isEmpty {
                ContentUnavailableView {
                    Label("Ni še virov IPTV", systemImage: "tv")
                } description: {
                    Text("Dodaj seznam M3U, prijavo Xtream ali portal Stalker svojega ponudnika.")
                } actions: {
                    Button("Dodaj vir") { isAdding = true }
                }
            }
        } screen: { (destination: IPTVSourcesDestination) in
            switch destination {
            case .open(let source): IPTVSourceView(session: store.session(for: source))
            case .edit(let source): IPTVSourceEditor(source: source)
            case .saved(let list): SavedChannelsView(list: list)
            }
        }
        .navigationTitle("IPTV")
        .toolbar {
            ToolbarItem(placement: .primaryAction) { Button("Dodaj vir", systemImage: "plus") { isAdding = true } }
        }
        .sheet(isPresented: $isAdding) { IPTVSourceEditor(source: nil) }
        .alert("Odstranitev vira", item: $removing) { source in
            Button("Odstrani", role: .destructive) { remove(source) }
            Button("Prekliči", role: .cancel) {}
        } message: { source in
            Text("Odstranim vir IPTV \(source.name)? Odstrani se tudi shranjena prijava.")
        }
        .errorAlert($errorMessage)
    }

    private func detail(_ source: IPTVSource) -> String {
        refreshing.contains(source.id) ? String(localized: "Osveževanje …") : source.kind.title
    }

    private func refresh(_ source: IPTVSource) {
        guard refreshing.insert(source.id).inserted else { return }
        Task {
            let session = store.session(for: source)
            await session.refresh()
            refreshing.remove(source.id)
            if let message = session.announceRefresh() { errorMessage = message }
        }
    }

    private func remove(_ source: IPTVSource) {
        do {
            try store.remove(source)
            BroadcastAnnouncement.post(String(localized: "Vir IPTV je odstranjen."))
        } catch {
            errorMessage = error.localizedDescription
        }
    }
}
