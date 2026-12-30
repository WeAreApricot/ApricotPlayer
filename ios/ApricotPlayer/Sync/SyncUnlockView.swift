import SwiftUI

/// Asks for the secret of an encrypted backup. It is used once and not saved.
struct SyncUnlockView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    let model: SyncModel
    let files: SyncImport
    @State private var secret = ""
    @FocusState private var isSecretFocused: Bool
    @AccessibilityFocusState private var isErrorFocused: Bool

    var body: some View {
        Form {
            if let error = model.unlockError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .accessibilityFocused($isErrorFocused)
                }
            }
            Section {
                if let name = files.lockedNames.first { LabeledContent("Varnostna kopija", value: name) }
                SecureField("Geslo ali obnovitveni ključ", text: $secret)
                    .textContentType(.password)
                    .focused($isSecretFocused)
                    .submitLabel(.go)
                    .onSubmit(unlock)
            } footer: {
                Text("Vnesi geslo za sinhronizacijo ali obnovitveni ključ, ki je veljal, ko je kopija nastala. Uporabi se samo na tem iPhonu in se ne shrani. Pred uvozom boš videl vse spremembe.")
            }
            Section {
                if model.isWorking {
                    ProgressView("Odklepam kopijo")
                } else {
                    Button("Odkleni", action: unlock)
                        .disabled(secret.isEmpty)
                }
            }
        }
        .navigationTitle("Šifrirana kopija")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(model.isWorking)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Prekliči", role: .cancel) { dismiss() }
                    .disabled(model.isWorking)
            }
        }
        .onAppear { isSecretFocused = true }
        .onDisappear { secret = "" }
    }

    private func unlock() {
        guard !secret.isEmpty, !model.isWorking else { return }
        let entered = secret
        let remaining = files.lockedNames.count
        secret = ""
        Task {
            await model.unlock(files, secret: entered, library: library)
            if model.unlockError != nil {
                isErrorFocused = true
            } else if let next = model.locked?.lockedNames, let name = next.first, next.count < remaining {
                AccessibilityNotification.Announcement(String(localized: "Odkleni še kopijo \(name).")).post()
                isSecretFocused = true
            }
        }
    }
}
