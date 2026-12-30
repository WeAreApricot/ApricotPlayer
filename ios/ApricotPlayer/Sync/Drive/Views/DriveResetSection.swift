import SwiftUI

struct DriveResetSection: View {
    @Environment(DriveSyncModel.self) private var model
    let status: DriveStatus
    @State private var isUndoing = false
    @State private var isDisconnecting = false

    var body: some View {
        Section {
            if status.canUndo {
                Button("Razveljavi zadnjo sinhronizacijo", systemImage: "arrow.uturn.backward") { isUndoing = true }
                    .confirmationDialog(
                        "Obnovim iPhone pred zadnjo sinhronizacijo?", isPresented: $isUndoing, titleVisibility: .visible
                    ) {
                        Button("Razveljavi", role: .destructive, action: undo)
                    } message: {
                        Text("Priljubljene, seznami, zaznamki, položaji in zgodovina na iPhonu bodo takšni kot pred zadnjo sinhronizacijo, ki jih je spremenila. Podatki na računalnikih in v Google Drive ostanejo. Samodejna sinhronizacija se izklopi.")
                    }
            }
            Button("Prekini povezavo z Google Drive", systemImage: "link.badge.minus", role: .destructive) { isDisconnecting = true }
                .confirmationDialog(
                    "Prekinem povezavo z Google Drive?", isPresented: $isDisconnecting, titleVisibility: .visible
                ) {
                    Button("Prekini povezavo", role: .destructive, action: disconnect)
                } message: {
                    Text("Podatki ostanejo na iPhonu in v Google Drive.")
                }
        }
        .disabled(model.isWorking)
    }

    private func undo() { Task { await model.undo() } }
    private func disconnect() { Task { await model.disconnect() } }
}
