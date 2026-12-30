import SwiftUI

/// The name of this iPhone and the password. With existing encrypted data the
/// password or the recovery key opens it, otherwise the user sets a new one.
struct DriveSecretStep: View {
    @Environment(DriveSyncModel.self) private var model
    /// nil when the iPhone is already connected and only the password changed.
    let cloud: DriveCloud?
    @State private var name = UIDevice.current.name
    @State private var isEncrypted = true
    @State private var secret = ""
    @State private var repeated = ""
    @State private var problem: String?
    @AccessibilityFocusState private var isProblemFocused: Bool

    private var isNew: Bool { cloud == .empty }
    private var needsSecret: Bool { cloud != .plain && (!isNew || isEncrypted) }

    var body: some View {
        Form {
            if let text = problem ?? model.stepError {
                Section {
                    Label(text, systemImage: "exclamationmark.triangle")
                        .accessibilityFocused($isProblemFocused)
                }
            }
            if cloud != nil {
                Section("Ime naprave") { TextField("Ime naprave", text: $name) }
            }
            Section {
                if isNew { Toggle("Šifriraj podatke z geslom", isOn: $isEncrypted) }
                if needsSecret {
                    SecureField(text: $secret) {
                        if isNew { Text("Novo geslo za sinhronizacijo") } else { Text("Geslo ali obnovitveni ključ") }
                    }
                    .textContentType(isNew ? .newPassword : .password)
                    if isNew {
                        SecureField("Ponovi geslo", text: $repeated)
                            .textContentType(.newPassword)
                    }
                }
            } footer: {
                explanation
            }
            Section {
                if model.isWorking {
                    ProgressView("Pripravljam podatke")
                } else {
                    Button("Nadaljuj", action: go)
                        .disabled(needsSecret && secret.isEmpty)
                }
            }
        }
        .navigationTitle(cloud == nil ? "Novo geslo" : "Poveži iPhone")
        .onDisappear {
            secret = ""
            repeated = ""
        }
    }

    @ViewBuilder private var explanation: some View {
        switch cloud {
        case .empty:
            if isEncrypted {
                Text("Google podatkov ne bo mogel brati. Isto geslo vneseš na računalniku. Imeti mora vsaj 8 znakov.")
            } else {
                Text("Brez gesla lahko Google bere tvoje sinhronizirane podatke.")
            }
        case .plain:
            Text("Podatki v Google Drive niso šifrirani. Ta iPhone bo moral odobriti računalnik, ki že sinhronizira.")
        case .encrypted, nil:
            Text("Vnesi geslo za sinhronizacijo z računalnika. Z obnovitvenim ključem se iPhone poveže brez odobritve na računalniku. Shrani se samo v Keychain tega iPhona.")
        }
    }

    private func go() {
        problem = nil
        if isNew, isEncrypted {
            if secret.count < 8 {
                problem = String(localized: "Geslo mora imeti vsaj 8 znakov.")
            } else if secret != repeated {
                problem = String(localized: "Gesli se ne ujemata.")
            }
        }
        guard problem == nil else {
            isProblemFocused = true
            return
        }
        let secret = needsSecret ? secret : nil
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        Task {
            if let cloud {
                await model.connect(DriveSetup(name: name.isEmpty ? "iPhone" : name, secret: secret), to: cloud)
            } else if let secret {
                await model.unlock(secret)
            }
            if model.stepError != nil { isProblemFocused = true }
        }
    }
}
