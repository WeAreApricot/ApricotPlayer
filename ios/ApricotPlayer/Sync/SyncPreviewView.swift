import SwiftUI

struct SyncPreviewView: View {
    @Environment(Library.self) private var library
    @Environment(\.dismiss) private var dismiss
    @Bindable var model: SyncModel
    let preview: SyncPreview

    var body: some View {
        let changes = preview.plan.changes(choices: model.decision.choices, deleting: model.decision.deleting)
        let deletions = preview.plan.deletions

        List {
            if changes.isEmpty && preview.plan.conflicts.isEmpty && deletions.isEmpty {
                Text("Vse je že usklajeno.")
            }
            if !preview.plan.conflicts.isEmpty { SyncConflictSection(model: model, preview: preview) }
            if !deletions.isEmpty {
                Section {
                    Toggle("Upoštevaj izbrise", isOn: $model.decision.deleting)
                    SyncChangeGroup(title: "Čaka na izbris", changes: deletions)
                } footer: {
                    Text("Ti vnosi manjkajo na eni strani. Dokler možnost ni vklopljena, ostanejo na drugi strani.")
                }
            }
            SyncChangeSection(title: "Na iPhone", changes: changes.filter { $0.target == .phone })
            SyncChangeSection(title: "Na računalnik", changes: changes.filter { $0.target == .computer })
            if preview.skipped > 0 {
                Section {
                    LabeledContent("Izpuščeno", value: preview.skipped, format: .number)
                } footer: {
                    Text("Lokalne datoteke, zasebni naslovi, IPTV, AudioVault, YouTube in Spotify ostanejo samo tam, kjer so.")
                }
            }
            if model.isWorking { ProgressView("Zapisujem spremembe") }
        }
        .navigationTitle("Pregled sprememb")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(model.isWorking)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Prekliči", role: .cancel) { dismiss() }
                    .disabled(model.isWorking)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button(preview.folder == nil ? "Uvozi" : "Sinhroniziraj", action: apply)
                    .disabled(model.isWorking)
            }
        }
    }

    private func apply() { Task { await model.apply(to: library) } }
}
