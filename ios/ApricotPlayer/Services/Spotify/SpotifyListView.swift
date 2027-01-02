import SwiftUI

/// Search results, an album, an artist or another list from Spotify.
struct SpotifyListView: View {
    @State private var source: SpotifySource
    @State private var list: PagedList<SpotifyItem>

    init(source: SpotifySource) {
        _source = State(initialValue: source)
        _list = State(initialValue: Self.list(source))
    }

    var body: some View {
        // What one account saw is not for the next one.
        gate.onChange(of: generation) { list = Self.list(source) }
    }

    @ViewBuilder private var gate: some View {
        if let account = ServiceAccount.spotify, !account.isSignedIn {
            List { SpotifySignInSection(account: account) }.navigationTitle(source.title)
        } else {
            content
        }
    }

    private var generation: Int? { ServiceAccount.spotify?.generation }

    private var content: some View {
        ReturningList(rowIDs: ["play"] + list.rows.map(\.id)) { (navigator: ListNavigator<SpotifyRoute>) in
            if case .search(let query, let kind) = source {
                Picker("Vrsta vsebine", selection: Binding(get: { kind }, set: { source = .search(query, $0) })) {
                    Text("Vse").tag(SpotifyItem.Kind?.none)
                    ForEach(SpotifyItem.Kind.allCases, id: \.self) { Text($0.plural).tag(SpotifyItem.Kind?.some($0)) }
                }
            }
            if case .inside(let item) = source {
                Section {
                    Button("Predvajaj", systemImage: "play.fill") { playAll(item, navigator) }
                        .disabled(item.kind == .show && list.rows.isEmpty)
                        .accessibilityFocused(navigator.focus, equals: "play")
                        .id("play")
                    if item.kind != .artist { SpotifySaveButton(item: item) }
                }
            }
            Section {
                PagedRows(list: list, navigator: navigator) { row in
                    SpotifyRow(item: row.item) { navigator.present(.add(row.item), from: row.id) } open: { open(row, navigator) }
                }
            }
            Section {
                Link(destination: source.link) { Label("Odpri v Spotifyju", systemImage: "arrow.up.right.square") }
            }
        } screen: { route in
            SpotifyRouteView(route: route)
        }
        .navigationTitle(source.title)
        .task(id: ObjectIdentifier(list)) { await list.start() }
        .refreshable { await list.refresh() }
        .onChange(of: source) { list = Self.list(source) }
        .onChange(of: list.phase) { old, new in
            if case .search = source, old == .loading, new == .loaded, !list.rows.isEmpty {
                Announcer.post(String(localized: "Število: \(list.rows.count)"))
            }
        }
    }

    private func open(_ row: PagedList<SpotifyItem>.Row, _ navigator: ListNavigator<SpotifyRoute>) {
        let index = list.rows.firstIndex { $0.id == row.id } ?? 0
        if let request = SpotifyRequest(list.items, at: index, in: source) {
            play(request, from: row.id, navigator)
        } else {
            navigator.open(.list(.inside(row.item)), from: row.id)
        }
    }

    private func playAll(_ item: SpotifyItem, _ navigator: ListNavigator<SpotifyRoute>) {
        // A show is not a context Spotify plays for other apps, so its episodes are named one by one.
        let request = item.kind == .show ? SpotifyRequest(list.items, at: 0, in: source) : .context(item.uri, from: nil)
        if let request { play(request, from: "play", navigator) }
    }

    private func play(_ request: SpotifyRequest, from row: String, _ navigator: ListNavigator<SpotifyRoute>) {
        Task { await SpotifyPlayer.shared.play(request) }
        navigator.open(.player, from: row)
    }

    private static func list(_ source: SpotifySource) -> PagedList<SpotifyItem> {
        PagedList { next in
            guard let api = SpotifyAPI.shared else { throw ServiceError.signIn }
            return try await api.page(source, after: next)
        }
    }
}
