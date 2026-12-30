import SwiftUI

/// Commands for the selected files, without dragging.
struct FilesSelectionBar: View {
    let count: Int
    let shared: [SharedFile]
    let move: () -> Void
    let convert: () -> Void
    let delete: () -> Void

    var body: some View {
        Button("Premakni izbrano v mapo", systemImage: "folder", action: move).disabled(count == 0)
        ShareLink(items: shared) { SharePreview($0.name) } label: { Label("Deli izbrano", systemImage: "square.and.arrow.up") }
            .disabled(count == 0)
        Button("Pretvori izbrano", systemImage: "arrow.triangle.2.circlepath", action: convert).disabled(count == 0)
        Spacer()
        Text("Izbrano: \(count)")
        Spacer()
        Button("Izbriši izbrano", systemImage: "trash", role: .destructive, action: delete).disabled(count == 0)
    }
}
