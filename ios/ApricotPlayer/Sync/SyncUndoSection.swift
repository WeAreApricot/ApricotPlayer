import SwiftUI

struct SyncUndoSection: View {
    @Environment(Library.self) private var library
    let model: SyncModel
    @State private var isConfirming = false

    var body: some View {
        Section {
            Button("Razveljavi zadnjo sinhronizacijo", systemImage: "arrow.uturn.backward", action: confirm)
                .confirmationDialog(
                    "Obnovim stanje pred zadnjo sinhronizacijo?", isPresented: $isConfirming,
                    titleVisibility: .visible
                ) {
                    Button("Razveljavi", role: .destructive, action: undo)
                } message: {
                    Text("Obnovijo se tudi priljubljene, seznami, zaznamki, položaji in zgodovina, ki si jih na iPhonu spremenil pozneje. Razveljavitev lahko znova razveljaviš.")
                }
        }
    }

    private func confirm() { isConfirming = true }
    private func undo() { Task { await model.undo(library: library) } }
}
