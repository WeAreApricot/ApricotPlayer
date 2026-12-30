import SwiftUI

/// Asks for a name. A name that cannot be used stays in the field with the reason below it.
struct PlaylistNameView: View {
    let naming: PlaylistNaming
    let save: (String) throws(PlaylistNameError) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var name: String
    @State private var problem: String?
    @FocusState private var isEditing: Bool
    @AccessibilityFocusState private var isProblemFocused: Bool

    init(naming: PlaylistNaming, save: @escaping (String) throws(PlaylistNameError) -> Void) {
        self.naming = naming
        self.save = save
        _name = State(initialValue: naming.currentName)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Ime seznama", text: $name)
                        .focused($isEditing)
                        .submitLabel(.done)
                        .onSubmit(submit)
                } footer: {
                    if let problem {
                        Label(problem, systemImage: "exclamationmark.triangle")
                            .accessibilityFocused($isProblemFocused)
                    }
                }
            }
            .navigationTitle(naming.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Shrani", action: submit)
                }
            }
            .defaultFocus($isEditing, true)
        }
        .presentationDetents([.medium, .large])
    }

    private func submit() {
        do {
            try save(name)
            dismiss()
        } catch {
            problem = error.localizedDescription
            isProblemFocused = true
        }
    }
}
