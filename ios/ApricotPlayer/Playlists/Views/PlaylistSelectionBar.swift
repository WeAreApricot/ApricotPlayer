import SwiftUI

/// Moves or removes the selected entries without dragging.
struct PlaylistSelectionBar: View {
    let count: Int
    let canMove: Bool
    let move: (PlaylistMove) -> Void
    let remove: () -> Void

    var body: some View {
        Menu("Premakni izbrano", systemImage: "arrow.up.arrow.down") {
            ForEach(PlaylistMove.allCases) { step in
                Button(step.title, systemImage: step.symbol) { move(step) }
            }
        }
        .disabled(count == 0 || !canMove)
        Spacer()
        Text("Izbrano: \(count)")
        Spacer()
        Button("Odstrani izbrano s seznama", systemImage: "trash", role: .destructive, action: remove)
            .disabled(count == 0)
    }
}
