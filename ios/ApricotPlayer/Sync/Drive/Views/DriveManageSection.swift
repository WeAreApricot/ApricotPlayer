import SwiftUI

struct DriveManageSection: View {
    @Environment(DriveSyncModel.self) private var model
    let status: DriveStatus

    var body: some View {
        Section {
            NavigationLink {
                DriveConflictsView()
            } label: {
                LabeledContent("Čaka na tvojo odločitev", value: status.state.conflicts.count, format: .number)
            }
            NavigationLink {
                DriveDevicesView()
            } label: {
                LabeledContent("Naprave") {
                    if status.waiting.isEmpty {
                        Text(status.state.devices.count, format: .number)
                    } else {
                        Text("Čaka na odobritev: \(status.waiting.count)")
                    }
                }
            }
            NavigationLink("Kaj se sinhronizira") { DriveCategoriesView() }
            if status.state.code != nil {
                NavigationLink("Obnovitveni ključ") { DriveRecoveryKeyView() }
            }
            Toggle("Samodejna sinhronizacija", isOn: automatic)
        } footer: {
            Text("Samodejno sinhronizira ob odprtju aplikacije, ob odhodu iz nje in po koncu poslušanja.")
        }
    }

    private var automatic: Binding<Bool> {
        Binding { status.isAutomatic } set: { isOn in Task { await model.setAutomatic(isOn) } }
    }
}
