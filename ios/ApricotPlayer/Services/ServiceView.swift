import SwiftUI

struct ServiceView: View {
    let service: OnlineService
    @State private var input = ""

    var body: some View {
        let term = input.trimmingCharacters(in: .whitespacesAndNewlines)
        List {
            Section {
                TextField("Iskanje ali povezava", text: $input)
                    .autocorrectionDisabled().textInputAutocapitalization(.never)
                if let url = OnlineService.link(term), OnlineService.of(url) == service {
                    ServiceLink(service: service, url: url)
                } else if !term.isEmpty, !term.contains("://") {
                    Link("Poišči na spletu", destination: service.search(term))
                }
            }
            Section {
                Link(service.name, destination: service.home)
                switch service {
                case .youtube:
                    Link("Naročnine", destination: service.home.appending(path: "feed/subscriptions"))
                    Link("Seznami predvajanja", destination: service.home.appending(path: "feed/playlists"))
                    Link("Poslušaj pozneje", destination: service.home.appending(path: "playlist").appending(queryItems: [.init(name: "list", value: "WL")]))
                    Link("Priljubljene", destination: service.home.appending(path: "playlist").appending(queryItems: [.init(name: "list", value: "LL")]))
                    Link("Zgodovina", destination: service.home.appending(path: "feed/history"))
                case .spotify:
                    Link("Knjižnica", destination: service.home.appending(path: "collection"))
                    Link("Priljubljene", destination: service.home.appending(path: "collection/tracks"))
                    Link("Seznami predvajanja", destination: service.home.appending(path: "collection/playlists"))
                case .soundCloud:
                    Link("Knjižnica", destination: service.home.appending(path: "you/library"))
                    Link("Priljubljene", destination: service.home.appending(path: "you/likes"))
                    Link("Seznami predvajanja", destination: service.home.appending(path: "you/sets"))
                }
            }
        }
        .navigationTitle(service.name)
    }
}
