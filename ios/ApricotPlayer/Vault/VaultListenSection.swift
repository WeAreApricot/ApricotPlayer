import SwiftUI

/// Recordings that play directly from AudioVault.
struct VaultListenSection: View {
    let title: VaultTitle
    let model: VaultModel

    var body: some View {
        Section {
            if model.email == nil {
                Button("Prijavi se za poslušanje", systemImage: "person.crop.circle") { model.requestSignIn() }
            } else if title.category == .movies {
                TrackRow(track: VaultPart(number: title.id).track(name: title.name, title: title))
            } else {
                episodes
            }
        } header: {
            Text(title.category == .movies ? "Posnetek" : "Epizode")
        } footer: {
            VStack(alignment: .leading) {
                if case .ready(let package) = model.episodes[title.id], package.skipped > 0 {
                    Text("Posnetki v zapisu, ki ga iPhone ne podpira: \(package.skipped)")
                }
                Text("Posnetek se predvaja takoj prek spleta. Prenos ni potreben.")
            }
        }
        .task(id: model.email) {
            guard title.category == .shows, model.email != nil, model.opensEpisodesByItself else { return }
            await model.loadEpisodes(of: title)
        }
    }

    @ViewBuilder private var episodes: some View {
        switch model.episodes[title.id] {
        case .loading:
            ProgressView("Nalaganje epizod")
        case .ready(let package):
            VaultTrackRows(tracks: package.tracks(of: title))
        case .failed(let error):
            Text(error.localizedDescription)
            Button("Poskusi znova", systemImage: "arrow.clockwise", action: load)
        case nil:
            Button("Prikaži epizode", systemImage: "list.bullet", action: load)
        }
    }

    private func load() {
        Task { await model.loadEpisodes(of: title) }
    }
}
