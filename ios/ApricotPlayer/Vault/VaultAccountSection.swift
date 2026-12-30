import SwiftUI

struct VaultAccountSection: View {
    let model: VaultModel

    @State private var signOutError: String?

    var body: some View {
        Section {
            if let email = model.email {
                LabeledContent("Račun", value: email)
                Button("Odjava iz AudioVaulta") {
                    Task { await signOut() }
                }
            } else {
                Button("Prijava v AudioVault") { model.isSigningIn = true }
                Link("Ustvari račun na strani AudioVault", destination: VaultAddress.register)
            }
            Link("Pravila in pomoč AudioVault", destination: VaultAddress.help)
        } header: {
            Text("Račun in vir")
        } footer: {
            if let signOutError {
                Text(signOutError)
            } else {
                Text("Iskanje deluje brez prijave. Za prenos potrebuješ svoj račun AudioVault.")
            }
        }
    }

    private func signOut() async {
        do {
            try await model.signOut()
            signOutError = nil
        } catch {
            signOutError = error.localizedDescription
        }
    }
}
