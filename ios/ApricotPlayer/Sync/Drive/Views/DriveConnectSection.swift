import SwiftUI

struct DriveConnectSection: View {
    @Environment(DriveSyncModel.self) private var model

    var body: some View {
        Section {
            if model.isSignedIn {
                Button("Nadaljuj povezovanje", systemImage: "link", action: beginSetup)
                    .disabled(model.isWorking)
                DriveSignInButton(title: "Uporabi drug račun Google")
            } else {
                DriveSignInButton(title: "Prijavi se z Googlom")
            }
            if model.isWorking { ProgressView("Preverjam Google Drive") }
        } footer: {
            Text("Priljubljene, Poslušaj pozneje, seznami, zaznamki, položaji in zgodovina se uskladijo z računalniki, ki uporabljajo isti račun. Aplikacija vidi samo podatke, ki jih je sama shranila v Google Drive. Pred prvim zapisom boš videl vse spremembe.")
        }
    }

    private func beginSetup() { Task { await model.beginSetup() } }
}
