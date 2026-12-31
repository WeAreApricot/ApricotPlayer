import SwiftUI

struct VaultSignInView: View {
    let model: VaultModel

    private enum Field { case email, password }

    @Environment(\.dismiss) private var dismiss
    @State private var email = ""
    @State private var password = ""
    @State private var remember = true
    @State private var isWorking = false
    @State private var errorText: String?
    @State private var task: Task<Void, Never>?
    @FocusState private var field: Field?
    @AccessibilityFocusState private var isErrorFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                if let errorText {
                    Section {
                        Label(errorText, systemImage: "exclamationmark.triangle")
                            .accessibilityFocused($isErrorFocused)
                    }
                }
                Section {
                    TextField("E-poštni naslov", text: $email)
                        .textContentType(.username)
                        .keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($field, equals: .email)
                        .submitLabel(.next)
                        .onSubmit { field = .password }
                    SecureField("Geslo", text: $password)
                        .textContentType(.password)
                        .focused($field, equals: .password)
                        .submitLabel(.go)
                        .onSubmit(signIn)
                    Toggle("Zapomni si prijavo", isOn: $remember)
                } footer: {
                    Text("Prijava se shrani samo v Keychain te naprave. Geslo se pošlje neposredno strežniku AudioVault.")
                }
                Section {
                    if isWorking {
                        ProgressView("Prijavljanje")
                    } else {
                        Button("Prijava", action: signIn)
                            .disabled(canSignIn == false)
                    }
                    Link("Ustvari račun na strani AudioVault", destination: VaultAddress.register)
                }
            }
            .navigationTitle("Prijava v AudioVault")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči", role: .cancel) { dismiss() }
                }
            }
        }
        .onDisappear { task?.cancel() }
    }

    private var canSignIn: Bool {
        isWorking == false && password.isEmpty == false && email.contains { $0.isWhitespace == false }
    }

    private func signIn() {
        guard canSignIn else { return }
        isWorking = true
        errorText = nil
        field = nil
        task = Task {
            defer { isWorking = false }
            do {
                try await model.signIn(email: email, password: password, remember: remember)
            } catch is CancellationError {
                return
            } catch {
                errorText = error.localizedDescription
                isErrorFocused = true
            }
        }
    }
}
