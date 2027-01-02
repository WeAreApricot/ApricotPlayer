import SwiftUI

struct SpotifyView: View {
    @State private var input = ""
    @State private var message: String?
    let account: ServiceAccount

    var body: some View {
        Group {
            if account.isSignedIn { library } else { welcome }
        }
        .navigationTitle("Spotify")
        .errorAlert($message)
    }

    private var welcome: some View {
        List {
            SpotifySignInSection(account: account)
            Section {
                Link(destination: OnlineService.spotify.home) { Label("Odpri Spotify", systemImage: "arrow.up.right.square") }
            }
        }
    }

    private var library: some View {
        ReturningList(rowIDs: ["player", "search"] + rows.map(\.id)) { (navigator: ListNavigator<SpotifyRoute>) in
            Section {
                TextField("Iskanje v Spotifyju", text: $input)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { search(navigator) }
                if let url = OnlineService.link(input), OnlineService.of(url) == .spotify {
                    ServiceLink(service: .spotify, url: url)
                } else if !input.trimmed.isEmpty, !input.contains("://") {
                    Button("Poišči na spletu", systemImage: "magnifyingglass") { search(navigator) }
                        .accessibilityFocused(navigator.focus, equals: "search")
                        .id("search")
                }
            }
            Section {
                row("player", String(localized: "Predvajalnik"), "play.circle", .player, navigator)
                ForEach(rows) { row($0.id, $0.source.title, $0.symbol, .list($0.source), navigator) }
            }
            Section {
                Link(destination: OnlineService.spotify.home) { Label("Odpri Spotify", systemImage: "arrow.up.right.square") }
                Button("Odjava", systemImage: "rectangle.portrait.and.arrow.right", role: .destructive, action: signOut)
                Link(destination: URL(string: "https://www.spotify.com/account/apps/")!) {
                    Label("Dovoljenja pri Spotifyju", systemImage: "arrow.up.right.square")
                }
            } footer: {
                Text("Z odjavo ApricotPlayer pozabi prijavo. Dostop v celoti prekličeš na strani Spotify.")
            }
        } screen: { route in
            SpotifyRouteView(route: route)
        }
    }

    private struct LibraryRow: Identifiable {
        let id: String
        let source: SpotifySource
        let symbol: String
    }

    private var rows: [LibraryRow] {
        let kinds: [SpotifyItem.Kind] = [.track, .playlist, .album, .artist, .show, .episode]
        return kinds.map { LibraryRow(id: $0.rawValue, source: .library($0), symbol: $0.symbol) } + [
            LibraryRow(id: "recent", source: .recent, symbol: "clock.arrow.circlepath"),
            LibraryRow(id: "top", source: .top, symbol: "chart.bar"),
        ]
    }

    private func row(
        _ id: String, _ title: String, _ symbol: String, _ route: SpotifyRoute, _ navigator: ListNavigator<SpotifyRoute>
    ) -> some View {
        OpenRow(title: title, symbol: symbol) { navigator.open(route, from: id) }
            .frame(minHeight: 44)
            .accessibilityFocused(navigator.focus, equals: id)
            .id(id)
    }

    private func search(_ navigator: ListNavigator<SpotifyRoute>) {
        let query = input.trimmed
        guard !query.isEmpty, !query.contains("://") else { return }
        navigator.open(.list(.search(query, nil)), from: "search")
    }

    private func signOut() {
        do {
            try account.signOut()
            SpotifyPlayer.shared.clear()
            Announcer.post(String(localized: "Povezava je prekinjena"), isUrgent: true)
        } catch {
            message = error.localizedDescription
        }
    }
}
