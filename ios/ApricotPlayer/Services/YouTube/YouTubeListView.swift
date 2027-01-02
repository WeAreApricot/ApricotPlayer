import SwiftUI

/// Search results, a channel, a playlist or another list from YouTube.
struct YouTubeListView: View {
    @State private var source: YouTubeSource
    @State private var list: PagedList<YouTubeItem>

    init(source: YouTubeSource) {
        _source = State(initialValue: source)
        _list = State(initialValue: Self.list(source))
    }

    var body: some View {
        ReturningList(rowIDs: ["playlists"] + list.rows.map(\.id)) { (navigator: ListNavigator<YouTubeRoute>) in
            if case .search(let query, let kind) = source {
                Picker("Vrsta vsebine", selection: Binding(get: { kind }, set: { source = .search(query, $0) })) {
                    Text("Vse").tag(YouTubeItem.Kind?.none)
                    Text("Video").tag(YouTubeItem.Kind?.some(.video))
                    Text("Kanali").tag(YouTubeItem.Kind?.some(.channel))
                    Text("Seznami predvajanja").tag(YouTubeItem.Kind?.some(.playlist))
                }
            }
            if case .channel(let channel) = source {
                OpenRow(title: String(localized: "Seznami predvajanja"), symbol: "music.note.list") {
                    navigator.open(.list(.channelPlaylists(channel)), from: "playlists")
                }
                .frame(minHeight: 44)
                .accessibilityFocused(navigator.focus, equals: "playlists")
                .id("playlists")
            }
            Section {
                PagedRows(list: list, navigator: navigator) { row in
                    YouTubeRow(item: row.item, add: canAdd ? { navigator.present(.add(row.item), from: row.id) } : nil) {
                        open(row, navigator)
                    }
                }
            }
            Section {
                Link(destination: source.link) { Label("Odpri na YouTubu", systemImage: "arrow.up.right.square") }
            }
        } screen: { route in
            YouTubeRouteView(route: route)
        }
        .navigationTitle(source.title)
        .task(id: ObjectIdentifier(list)) { await list.start() }
        .refreshable { await list.refresh() }
        .onChange(of: source) { list = Self.list(source) }
        // What one account saw is not for the next one.
        .onChange(of: YouTubeAPI.shared?.account?.generation) { if !isSearch { list = Self.list(source) } }
        .onChange(of: list.phase) { old, new in
            if case .search = source, old == .loading, new == .loaded, !list.rows.isEmpty {
                Announcer.post(String(localized: "Število: \(list.rows.count)"))
            }
        }
    }

    /// A search shows the same to everyone and uses the most of the daily allowance.
    private var isSearch: Bool { if case .search = source { true } else { false } }

    private var canAdd: Bool { YouTubeAPI.shared?.account?.isSignedIn == true }

    private func open(_ row: PagedList<YouTubeItem>.Row, _ navigator: ListNavigator<YouTubeRoute>) {
        switch row.item.kind {
        case .video:
            let videos = list.rows.filter { $0.item.kind == .video }
            navigator.open(.play(videos.map(\.item), videos.firstIndex { $0.id == row.id } ?? 0), from: row.id)
        case .channel: navigator.open(.list(.channel(row.item)), from: row.id)
        case .playlist: navigator.open(.list(.playlist(row.item)), from: row.id)
        }
    }

    private static func list(_ source: YouTubeSource) -> PagedList<YouTubeItem> {
        PagedList { page in
            guard let api = YouTubeAPI.shared, !source.isPersonal || api.account?.isSignedIn == true else { throw ServiceError.signIn }
            return try await api.page(source, after: page)
        }
    }
}
