import SwiftUI

/// What a chosen backup holds, next to what is on the phone. Nothing changes before the confirmation.
struct RestorePreviewView: View {
    let preview: RestorePreview
    let model: BackupModel
    let stores: PhoneStores
    @Environment(DriveSyncModel.self) private var drive
    @Environment(\.dismiss) private var dismiss
    @State private var isConfirming = false

    var body: some View {
        Form {
            Section {
                LabeledContent("Narejena") { Text(preview.backup.date, format: .dateTime.day().month().year().hour().minute()) }
                LabeledContent("Različica", value: preview.backup.appVersion)
                if preview.backup.omitted > 0 {
                    LabeledContent("Izpuščeni zasebni vnosi", value: preview.backup.omitted, format: .number)
                }
            }
            Section {
                let saved = preview.saved.rows
                let current = preview.current.rows
                ForEach(saved.indices, id: \.self) { index in
                    let row = (saved[index], current[index])
                    LabeledContent {
                        Text("\(row.0.count), zdaj \(row.1.count)")
                    } label: {
                        Text(row.0.name)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(Text(row.0.name))
                    .accessibilityValue(Text("V kopiji \(row.0.count), zdaj \(row.1.count)"))
                }
            } header: {
                Text("V kopiji in zdaj na iPhonu")
            } footer: {
                Text("Obnovitev zamenja te podatke in nastavitve. Zasebni viri, prijave, prenosi in zvočne datoteke na tem iPhonu ostanejo. Datotek, ki jih na iPhonu ni, kopija ne prinese.")
            }
            Section {
                if model.work == .restoring {
                    ProgressView("Obnavljam podatke")
                } else {
                    Button("Obnovi", systemImage: "arrow.counterclockwise") { isConfirming = true }
                        .confirmationDialog("Zamenjam podatke na iPhonu s kopijo?", isPresented: $isConfirming, titleVisibility: .visible) {
                            Button("Zamenjaj podatke", role: .destructive) { Task { await model.restore(preview, to: stores, drive: drive) } }
                        } message: {
                            Text("Predvajanje se ustavi. Prejšnje stanje se shrani, zato lahko obnovitev razveljaviš.")
                        }
                }
            }
        }
        .navigationTitle("Predogled kopije")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) { Button("Prekliči") { dismiss() }.disabled(model.work != nil) }
        }
        .interactiveDismissDisabled(model.work != nil)
    }
}
