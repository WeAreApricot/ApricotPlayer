import SwiftUI

struct YouTubeView: View {
    @State private var input = ""
    private let account = ServiceAccount.youtube
    private let home = OnlineService.youtube.home

    var body: some View {
        ReturningList(rowIDs: ["search", "popular", "subscriptions", "playlists", "liked"]) { (navigator: ListNavigator<YouTubeRoute>) in
            Section {
                TextField("Iskanje ali povezava", text: $input)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                    .submitLabel(.search)
                    .onSubmit { search(navigator) }
                if let url = OnlineService.link(input), OnlineService.of(url) == .youtube {
                    ServiceLink(service: .youtube, url: url)
                } else if !input.trimmed.isEmpty, !input.contains("://") {
                    Button("Poišči na spletu", systemImage: "magnifyingglass") { search(navigator) }
                        .accessibilityFocused(navigator.focus, equals: "search")
                        .id("search")
                }
            }
            Section {
                if account?.isSignedIn == true {
                    row(.subscriptions, "subscriptions", "person.2", navigator)
                    row(.playlists, "playlists", "music.note.list", navigator)
                    row(.liked, "liked", "heart", navigator)
                }
                row(.popular, "popular", "chart.line.uptrend.xyaxis", navigator)
            }
            if let account, !account.isSignedIn {
                Section {
                    ServiceSignInButton(account: account)
                } footer: {
                    Text("S prijavo odpreš svoje naročnine, sezname in priljubljene. Iskanje deluje tudi brez nje.")
                }
            }
            Section {
                link("Poslušaj pozneje", home.appending(path: "playlist").appending(queryItems: [.init(name: "list", value: "WL")]))
                link("Zgodovina", home.appending(path: "feed/history"))
            } header: {
                Text("Na strani YouTube")
            } footer: {
                Text("Teh dveh seznamov YouTube drugim aplikacijam ne da.")
            }
            Section {
                if let account, account.isSignedIn { YouTubeSignOutButton(account: account) }
                link("Pogoji storitve YouTube", URL(string: "https://www.youtube.com/t/terms")!)
                link("Googlov pravilnik o zasebnosti", URL(string: "https://policies.google.com/privacy")!)
            }
        } screen: { route in
            YouTubeRouteView(route: route)
        }
        .navigationTitle("YouTube")
    }

    private func row(_ source: YouTubeSource, _ id: String, _ symbol: String, _ navigator: ListNavigator<YouTubeRoute>) -> some View {
        OpenRow(title: source.title, symbol: symbol) { navigator.open(.list(source), from: id) }
            .frame(minHeight: 44)
            .accessibilityFocused(navigator.focus, equals: id)
            .id(id)
    }

    private func link(_ title: LocalizedStringKey, _ url: URL) -> some View {
        Link(destination: url) { Label(title, systemImage: "arrow.up.right.square") }
    }

    private func search(_ navigator: ListNavigator<YouTubeRoute>) {
        let query = input.trimmed
        guard !query.isEmpty, !query.contains("://") else { return }
        navigator.open(.list(.search(query, nil)), from: "search")
    }
}
