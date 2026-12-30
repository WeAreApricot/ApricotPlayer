import SwiftUI

/// Chooses a library folder for the given files.
struct MoveFilesView: View {
    let ids: Set<Track.ID>
    let moved: (String?) -> Void
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""

    private var newName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        let current = Set(library.tracks.filter { ids.contains($0.id) }.map(\.folder))
        NavigationStack {
            Form {
                Section("Nova mapa") {
                    TextField("Ime mape", text: $name)
                        .submitLabel(.done)
                        .onSubmit(create)
                    Button("Ustvari in premakni", systemImage: "folder.badge.plus", action: create)
                        .disabled(newName.isEmpty)
                }
                Section {
                    Button("Brez mape", systemImage: "tray") { move(to: nil) }
                        .disabled(current == [nil])
                    ForEach(library.fileFolders, id: \.self) { folder in
                        Button(folder, systemImage: "folder") { move(to: folder) }
                            .accessibilityAddTraits(current == [folder] ? .isSelected : [])
                            .disabled(current == [folder])
                    }
                } header: {
                    Text("Obstoječe mape")
                } footer: {
                    Text("Mapa ureja knjižnico. Položaji, zaznamki in seznami ostanejo nespremenjeni.")
                }
            }
            .navigationTitle("Premakni v mapo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() } } }
        }
    }

    private func create() {
        guard !newName.isEmpty else { return }
        // The same name in other letter case would look like two equal folders.
        let known = library.fileFolders.first { $0.localizedCaseInsensitiveCompare(newName) == .orderedSame }
        move(to: known ?? newName)
    }

    private func move(to folder: String?) {
        library.moveFiles(ids, to: folder)
        moved(folder)
        dismiss()
    }
}
