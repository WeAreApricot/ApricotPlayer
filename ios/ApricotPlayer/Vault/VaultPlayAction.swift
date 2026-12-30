import SwiftUI

/// Plays a film straight from a list of titles.
struct VaultPlayAction: View {
    let title: VaultTitle
    let model: VaultModel

    @Environment(Player.self) private var player

    var body: some View {
        if title.category == .movies {
            Button("Predvajaj", systemImage: "play.fill") {
                if model.email == nil, model.savedTitle(for: title) == nil { model.requestSignIn(then: play) } else { play() }
            }
            .tint(.accentColor)
        }
    }

    private func play() {
        player.play(VaultPart(number: title.id).track(name: title.name, title: title))
    }
}
