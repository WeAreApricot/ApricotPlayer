import SwiftUI

/// The first merge, before anything is written on either side.
struct DriveMergeStep: View {
    @Environment(DriveSyncModel.self) private var model
    let merge: DriveFirstMerge
    @AccessibilityFocusState private var focus: Target?

    private enum Target { case heading, problem }

    var body: some View {
        List {
            if let error = model.stepError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .accessibilityFocused($focus, equals: .problem)
                }
            }
            Section {
                Text("Preglej, kaj se bo spremenilo. Nič še ni zapisano.")
                    .accessibilityFocused($focus, equals: .heading)
                if merge.changes.isEmpty { Text("Vse je že usklajeno.") }
                if merge.conflicts > 0 {
                    LabeledContent("Čaka na tvojo odločitev po združitvi", value: merge.conflicts, format: .number)
                }
            }
            SyncChangeSection(title: "Na iPhone", changes: merge.changes.filter { $0.target == .phone })
            SyncChangeSection(title: "V Google Drive in na računalnike", changes: merge.changes.filter { $0.target == .computer })
            Section {
                if model.isWorking {
                    ProgressView("Združujem podatke")
                } else {
                    Button("Združi", systemImage: "arrow.triangle.merge", action: confirm)
                }
            } footer: {
                if merge.skipped > 0 {
                    Text("Vnosi, ki ostanejo samo tam, kjer so: \(merge.skipped). To so lokalne datoteke, zasebni naslovi, YouTube in Spotify.")
                }
            }
        }
        .navigationTitle("Prva združitev")
        .onAppear { focus = .heading }
    }

    private func confirm() {
        Task {
            await model.confirmFirstMerge()
            if model.stepError != nil { focus = .problem }
        }
    }
}
