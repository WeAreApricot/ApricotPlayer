import SwiftUI

struct SyncConflictSection: View {
    @Bindable var model: SyncModel
    let preview: SyncPreview

    var body: some View {
        Section {
            Menu("Izberi za vse", systemImage: "checklist") {
                Button("Odloči pozneje") { model.chooseForAll(.later) }
                Button("Obdrži iz iPhona") { model.chooseForAll(.phone) }
                Button("Obdrži iz računalnika") { model.chooseForAll(.computer) }
            }
            ForEach(preview.plan.conflicts) { conflict in
                Picker(selection: $model.decision[choiceFor: conflict.id]) {
                    Text("Odloči pozneje").tag(SyncConflict.Choice.later)
                    Text("iPhone: \(summary(conflict.phone))").tag(SyncConflict.Choice.phone)
                    Text("Računalnik: \(summary(conflict.computer))").tag(SyncConflict.Choice.computer)
                    if conflict.joined != nil {
                        Text("Združi oba").tag(SyncConflict.Choice.both)
                    }
                } label: {
                    Text(conflict.title)
                    Text(conflict.id.category.title)
                }
            }
        } header: {
            Text("Različne spremembe: \(preview.plan.conflicts.count)")
        } footer: {
            Text("Kar pustiš za pozneje, ostane na obeh straneh nespremenjeno.")
        }
    }

    private func summary(_ value: SyncValue?) -> String {
        value?.summary ?? String(localized: "Izbrisano")
    }
}
