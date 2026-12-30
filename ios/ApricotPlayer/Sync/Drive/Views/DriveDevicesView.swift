import SwiftUI

struct DriveDevicesView: View {
    @Environment(DriveSyncModel.self) private var model
    @State private var name = ""
    @State private var isRenaming = false
    @AccessibilityFocusState private var focused: String?

    private var devices: [(id: String, device: DriveDevice)] {
        (model.status?.state.devices ?? [:]).map { ($0.key, $0.value) }
            .sorted { ($1.device.last, $0.id) < ($0.device.last, $1.id) }
    }

    var body: some View {
        List {
            Section {
                ForEach(devices, id: \.id) { id, device in
                    let isMine = id == model.status?.state.device
                    DriveDeviceRow(device: device, isMine: isMine)
                        .accessibilityFocused($focused, equals: id)
                        .accessibilityActions {
                            if isMine { Button("Preimenuj", action: startRenaming) }
                            if !device.approved, !isMine { Button("Odobri napravo") { approve(id, device) } }
                        }
                        .contextMenu {
                            if isMine { Button("Preimenuj", systemImage: "pencil", action: startRenaming) }
                        }
                    if !device.approved, !isMine {
                        Button("Odobri napravo \(device.name)", systemImage: "checkmark.shield") { approve(id, device) }
                            .disabled(model.isWorking)
                    }
                }
            } footer: {
                Text("Odobri samo napravo, ki je tvoja. Napravo odstraniš v ApricotPlayerju na računalniku.")
            }
        }
        .navigationTitle("Naprave")
        .navigationBarTitleDisplayMode(.inline)
        .alert("Ime tega iPhona", isPresented: $isRenaming) {
            TextField("Ime naprave", text: $name)
            Button("Shrani", action: rename)
            Button("Prekliči", role: .cancel) {}
        }
    }

    private func startRenaming() {
        name = model.status?.state.name ?? ""
        isRenaming = true
    }

    private func rename() {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        Task { await model.rename(name) }
    }

    private func approve(_ id: String, _ device: DriveDevice) {
        Task {
            await model.approve(id, name: device.name)
            // The approval button is gone, so VoiceOver goes back to the device.
            if model.status?.state.devices[id]?.approved == true { focused = id }
        }
    }
}
