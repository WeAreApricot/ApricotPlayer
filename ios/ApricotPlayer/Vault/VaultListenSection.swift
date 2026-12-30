import SwiftUI

/// Recordings that play directly from AudioVault.
struct VaultListenSection: View {
    let title: VaultTitle
    let model: VaultModel

    @Environment(Player.self) private var player
    /// The first thing that replaces a button the listener has just used.
    @AccessibilityFocusState private var focusesResult: Bool

    var body: some View {
        Section {
            if model.email == nil {
                Button("Prijavi se za poslušanje", systemImage: "person.crop.circle") {
                    model.requestSignIn { if title.category == .movies { player.play(film) } }
                }
            } else if title.category == .movies {
                TrackRow(track: film, playbackButton: true)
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
    }

    private var film: Track { VaultPart(number: title.id).track(name: title.name, title: title) }

    @ViewBuilder private var episodes: some View {
        switch model.episodes[title.id] {
        case .single:
            TrackRow(track: film, playbackButton: true)
                .accessibilityFocused($focusesResult)
        case .loading:
            ProgressView("Nalaganje epizod")
        case .ready(let package):
            VaultTrackRows(tracks: package.tracks(of: title), focus: $focusesResult)
        case .failed(let error):
            Text(error.localizedDescription).accessibilityFocused($focusesResult)
            Button("Poskusi znova", systemImage: "arrow.clockwise", action: load)
        case nil:
            Button("Prikaži epizode", systemImage: "list.bullet", action: load)
        }
    }

    private func load() {
        Task {
            await model.loadEpisodes(of: title)
            // The new rows must be on the screen first.
            try? await Task.sleep(for: .milliseconds(300))
            focusesResult = true
        }
    }
}
