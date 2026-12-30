import SwiftUI

struct PodcastAddFeedView: View {
    @Environment(\.dismiss) private var dismiss
    let store: PodcastStore
    @State private var address = ""
    @State private var category = ""
    @State private var errorMessage: String?
    @State private var work: Task<Void, Never>?
    @FocusState private var isAddressFocused: Bool
    @AccessibilityFocusState private var isErrorFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Naslov vira", text: $address, prompt: Text(verbatim: "https://"))
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .focused($isAddressFocused)
                        .onSubmit(add)
                } footer: {
                    Text("Prilepi naslov RSS ali Atom oziroma povezavo do oddaje v Apple Podcasts.")
                }
                Section {
                    TextField("Kategorija, neobvezno", text: $category)
                    PodcastCategorySuggestions(categories: store.categories, selection: $category)
                }
                if let errorMessage {
                    Label(errorMessage, systemImage: "exclamationmark.triangle")
                        .accessibilityFocused($isErrorFocused)
                }
                if work != nil { ProgressView("Preverjanje vira") }
            }
            .navigationTitle("Dodaj podkast")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Dodaj", systemImage: "checkmark", action: add)
                        .disabled(work != nil || address.isEmpty)
                }
            }
            .defaultFocus($isAddressFocused, true)
            .onDisappear { work?.cancel() }
        }
    }

    private func add() {
        guard work == nil, !address.isEmpty else { return }
        errorMessage = nil
        work = Task {
            defer { work = nil }
            do {
                let feed = try await store.subscribe(to: address, category: category)
                PodcastSpeech.announce(String(localized: "Naročeno: \(feed.title)"))
                dismiss()
            } catch is CancellationError {
                return
            } catch {
                errorMessage = error.localizedDescription
                await Task.yield()
                isErrorFocused = true
            }
        }
    }
}
