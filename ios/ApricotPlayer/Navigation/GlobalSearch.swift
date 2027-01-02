import SwiftUI

/// The search tab. Results on this iPhone come while typing, those online after Search is pressed.
struct GlobalSearch: View {
    @Environment(Library.self) private var library
    @Environment(Downloads.self) private var downloads
    @State private var text = ""
    @State private var model: SearchModel?
    @State private var recent = RecentSearches()
    private let podcasts = PodcastStore.shared

    var body: some View {
        NavigationStack {
            Group {
                if let model { list(SearchResults(model: model, library: library, downloads: downloads)) }
            }
            .navigationTitle("Iskanje")
            .searchable(text: $text, prompt: "Naslov, avtor ali postaja")
            .onSubmit(of: .search, submit)
            .onChange(of: text) { model?.type(text) }
        }
        .task {
            if model == nil { model = makeModel() }
            await podcasts.load()
        }
    }

    private func list(_ results: SearchResults) -> some View {
        let model = results.model
        let sections = model.scope.sections
        let hasQuery = !model.query.isEmpty || !model.onlineQuery.isEmpty
        let shown = sections.map { (section: $0, hits: results.hits(in: $0)) }
        let ids = hasQuery ? shown.flatMap { SearchSectionRows.rowIDs($0.section, $0.hits) } + ["transcripts", "youtube", "spotify"] : recent.items.map(recentID)
        return ReturningList(rowIDs: ids) { (navigator: ListNavigator<SearchRoute>) in
            @Bindable var model = model
            Picker("Kje iščem", selection: $model.scope) {
                ForEach(SearchScope.allCases) { Text($0.name).tag($0) }
            }
            if hasQuery {
                if shown.allSatisfy({ $0.section.isOnline || $0.hits.isEmpty }), sections.contains(where: { !$0.isOnline }) {
                    Text(model.isSearching ? "Iščem na tem iPhonu" : "Na tem iPhonu ni zadetkov").foregroundStyle(.secondary)
                }
                ForEach(shown.filter { !$0.section.isOnline }, id: \.section) { entry in
                    SearchSectionRows(section: entry.section, hits: entry.hits, model: model, navigator: navigator)
                }
                if model.onlineQuery.isEmpty {
                    if sections.contains(where: \.isOnline), !text.contains("://") {
                        Section { Button("Poišči na spletu", systemImage: "globe", action: submit) }
                    }
                } else {
                    ForEach(shown.filter { $0.section.isOnline }, id: \.section) { entry in
                        SearchSectionRows(section: entry.section, hits: entry.hits, model: model, navigator: navigator)
                    }
                }
                elsewhere(model.query, navigator)
            } else {
                recentSection(navigator)
            }
        } screen: { route in
            SearchRouteView(route: route, results: results)
        }
        .recordsStations(results.stations(in: [.stations, .onlineStations]))
        // A wider scope after a search also asks the services that were not asked yet.
        .onChange(of: model.scope) { if !model.onlineQuery.isEmpty { submit() } }
    }

    private func elsewhere(_ query: String, _ navigator: ListNavigator<SearchRoute>) -> some View {
        Section("Drugje") {
            row(String(localized: "Išči po uvoženih prepisih"), "text.magnifyingglass", .transcripts(query), "transcripts", navigator)
            if !query.contains("://") {
                // Each service gets its own screen, and is asked only after this is chosen.
                if YouTubeAPI.shared == nil { link(.youtube, query) } else { row("YouTube", "play.rectangle", .youtube(query), "youtube", navigator) }
                if ServiceAccount.spotify == nil { link(.spotify, query) } else { row("Spotify", "music.note", .spotify(query), "spotify", navigator) }
                Link(destination: URL(string: "https://soundcloud.com/search")!.appending(queryItems: [URLQueryItem(name: "q", value: query)])) {
                    Label("Odpri iskanje na SoundCloudu", systemImage: "arrow.up.right.square")
                }
            }
        }
    }

    private func row(
        _ title: String, _ symbol: String, _ route: SearchRoute, _ id: String, _ navigator: ListNavigator<SearchRoute>
    ) -> some View {
        OpenRow(title: title, symbol: symbol) { navigator.open(route, from: id) }
            .frame(minHeight: 44)
            .accessibilityFocused(navigator.focus, equals: id)
            .id(id)
    }

    private func link(_ service: OnlineService, _ query: String) -> some View {
        Link(destination: service.search(query)) { Label(service.name, systemImage: "arrow.up.right.square") }
    }

    @ViewBuilder private func recentSection(_ navigator: ListNavigator<SearchRoute>) -> some View {
        if recent.items.isEmpty {
            Text("Vpiši iskanje. Zadetki s tega iPhona se pokažejo med tipkanjem, s spleta pa, ko pritisneš Išči.")
                .foregroundStyle(.secondary)
        } else {
            Section("Zadnja iskanja") {
                ForEach(recent.items, id: \.self) { item in
                    Button(item, systemImage: "clock.arrow.circlepath") {
                        text = item
                        submit()
                    }
                    .frame(minHeight: 44)
                    .swipeActions {
                        Button("Odstrani iskanje", systemImage: "trash", role: .destructive) {
                            navigator.willRemove(recentID(item))
                            recent.remove(item)
                        }
                    }
                    .accessibilityFocused(navigator.focus, equals: recentID(item))
                    .id(recentID(item))
                }
                Button("Počisti zadnja iskanja", systemImage: "trash", role: .destructive, action: recent.removeAll)
            }
        }
    }

    private func recentID(_ item: String) -> String { "recent:\(item)" }

    private func submit() {
        if library.keepsHistory { recent.add(text.trimmingCharacters(in: .whitespacesAndNewlines)) }
        model?.submit(text)
    }

    private func makeModel() -> SearchModel {
        // Reads only the saved catalogs; opening IPTV itself is what refreshes them.
        let vault = IPTVVault(directory: .broadcastDirectory, secrets: KeychainSecretStore())
        return SearchModel {
            let radio = RadioStore.shared.library
            return SearchCorpus(
                tracks: library.allTracks + downloads.items, playlists: library.playlists.map { ($0.id, $0.name) },
                bookmarks: library.bookmarks, feeds: podcasts.feeds,
                stations: radio.favorites + radio.myStations + radio.recent
            )
        } catalogs: {
            var catalogs: [(source: IPTVSource, channels: [IPTVChannel])] = []
            for source in IPTVStore.shared.sources {
                if let catalog = await vault.catalog(of: source.id) { catalogs.append((source, catalog.channels)) }
            }
            return catalogs
        }
    }
}
