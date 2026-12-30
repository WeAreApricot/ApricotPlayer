import SwiftUI

struct PlaylistMenu: View {
    let editor: PlaylistEditor
    let sort: (PlaylistArrangement) -> Void
    let undo: () -> Void
    let select: () -> Void
    let rename: () -> Void
    let export: (PlaylistFormat) -> Void

    var body: some View {
        Menu("Možnosti seznama", systemImage: "ellipsis.circle") {
            Button("Razveljavi zadnjo spremembo", systemImage: "arrow.uturn.backward", action: undo)
                .disabled(!editor.canUndo)
            Button("Izberi in premakni", systemImage: "checkmark.circle", action: select)
                .disabled(editor.entries.isEmpty)
            Menu("Trajno preuredi", systemImage: "arrow.up.and.down.text.horizontal") {
                ForEach(PlaylistArrangement.all) { arrangement in
                    Button(arrangement.title) { sort(arrangement) }
                }
            }
            .disabled(editor.entries.count < 2)
            Button("Preimenuj", systemImage: "pencil", action: rename)
            Menu("Izvozi", systemImage: "square.and.arrow.up") {
                ForEach(PlaylistFormat.allCases) { format in
                    Button(format.title) { export(format) }
                }
            }
            .disabled(editor.entries.isEmpty)
        }
    }
}
