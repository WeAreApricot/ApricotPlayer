import SwiftUI

struct RenameFolderView: View {
    let folder: String
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name: String

    init(folder: String) {
        self.folder = folder
        _name = State(initialValue: folder)
    }

    private var newName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var isTaken: Bool {
        library.fileFolders.contains { $0 != folder && $0.localizedCaseInsensitiveCompare(newName) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Ime mape", text: $name)
                if isTaken { Text("Mapa s tem imenom že obstaja.") }
            }
            .navigationTitle("Preimenuj mapo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Shrani") {
                        library.moveFiles(Set(library.tracks.filter { $0.folder == folder }.map(\.id)), to: newName)
                        dismiss()
                    }
                    .disabled(newName.isEmpty || newName == folder || isTaken)
                }
            }
        }
    }
}
