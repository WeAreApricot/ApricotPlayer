import SwiftUI

/// One movie or TV season: its download, its recordings and its page at AudioVault.
struct VaultTitleView: View {
    let title: VaultTitle
    let model: VaultModel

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
        // One request at most: a failed list waits for the listener.
        .task(id: model.email) {
            guard title.category == .shows, model.email != nil, model.savedTitle(for: title) == nil,
                  model.episodes[title.id] == nil, model.opensEpisodesByItself || model.cache.package(title.id) != nil else { return }
            await model.loadEpisodes(of: title)
        }
    }
}
