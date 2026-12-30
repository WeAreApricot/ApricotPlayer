import SwiftUI

/// One movie or TV season: its download, its recordings and its page at AudioVault.
struct VaultTitleView: View {
    let title: VaultTitle
    let model: VaultModel

    @Environment(Player.self) private var player
    @State private var opened = false
    @Environment(\.scenePhase) private var scenePhase

    /// The list is checked again after a sign-in and when the app returns, perhaps the next day.
    private struct Opening: Equatable {
        let email: String?
        let isActive: Bool
    }

    var body: some View {
        List {
            if let saved = model.savedTitle(for: title) {
                VaultRecordingsSection(saved: saved, model: model)
            } else {
                VaultListenSection(title: title, model: model)
                VaultDownloadSection(title: title, model: model)
            }
            Section("Vir") {
                Link("Odpri na strani AudioVault", destination: title.sourceURL)
            }
        }
        .navigationTitle(title.name)
        .navigationBarTitleDisplayMode(.inline)
        .vaultSignIn(model)
        .task {
            guard !opened, title.category == .movies else { return }
            opened = true
            await model.prepare()
            guard !Task.isCancelled else { return }
            model.updateCount()
            if let saved = model.savedTitle(for: title) {
                let tracks = model.tracks(of: saved)
                if tracks.contains(where: { $0.id == player.current?.id }) { player.resume() }
                else { player.playAll(tracks) }
            } else if model.email != nil, model.jobs[title.id] == nil {
                let part = VaultPart(number: title.id)
                guard model.opensEpisodesByItself || player.current?.id == part.trackID || model.cache.recording(part) != nil else { return }
                player.play(part.track(name: title.name, title: title))
            }
        }
        .task(id: Opening(email: model.email, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            model.updateCount()
            guard title.category == .shows, model.email != nil, model.savedTitle(for: title) == nil else { return }
            await model.showEpisodes(of: title)
        }
    }
}
