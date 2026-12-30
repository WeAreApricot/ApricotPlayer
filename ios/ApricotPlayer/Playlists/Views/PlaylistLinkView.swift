import SwiftUI

/// Adds a direct media link to a playlist.
struct PlaylistLinkView: View {
    let add: (Track) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var name = ""
    @State private var isInvalid = false
    @FocusState private var isEditing: Bool
    @AccessibilityFocusState private var isProblemFocused: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Povezava do posnetka", text: $address)
                        .keyboardType(.URL)
                        .textContentType(.URL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .focused($isEditing)
                    TextField("Naslov, ni obvezen", text: $name)
                } footer: {
                    if isInvalid {
                        Label("Vpiši neposredno povezavo do zvoka ali videa, brez uporabniškega imena ali gesla.", systemImage: "exclamationmark.triangle")
                            .accessibilityFocused($isProblemFocused)
                    }
                }
            }
            .navigationTitle("Dodaj povezavo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Dodaj", action: submit)
                }
            }
            .defaultFocus($isEditing, true)
        }
    }

    private func submit() {
        guard let track = MediaImport.direct(address, name: name) else {
            isInvalid = true
            isProblemFocused = true
            return
        }
        add(track)
        dismiss()
    }
}
