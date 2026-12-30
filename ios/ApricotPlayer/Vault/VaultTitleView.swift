import SwiftUI

/// One movie or TV season: its download, its recordings and its page at AudioVault.
struct VaultTitleView: View {
    let title: VaultTitle
    let model: VaultModel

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
        .task(id: Opening(email: model.email, isActive: scenePhase == .active)) {
            guard scenePhase == .active else { return }
            model.updateCount()
            guard title.category == .shows, model.email != nil, model.savedTitle(for: title) == nil else { return }
            await model.showEpisodes(of: title)
        }
    }
}
