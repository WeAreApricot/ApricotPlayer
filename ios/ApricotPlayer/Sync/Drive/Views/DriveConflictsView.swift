import SwiftUI

/// Records changed on two devices. Until the user decides, each side keeps its own.
struct DriveConflictsView: View {
    @Environment(DriveSyncModel.self) private var model
    @State private var deciding: DriveConflict?
    @AccessibilityFocusState(for: .voiceOver) private var focus: String?

    private static let empty = "empty"
    private var conflicts: [DriveConflict] { model.status?.state.conflicts ?? [] }

    var body: some View {
        List {
            if conflicts.isEmpty {
                Text("Nobena sprememba ne čaka na odločitev.")
                    .accessibilityFocused($focus, equals: Self.empty)
            }
            ForEach(conflicts) { conflict in
                Button { deciding = conflict } label: { DriveConflictRow(conflict: conflict) }
                    .buttonStyle(.plain)
                    .disabled(model.isWorking)
                    .accessibilityFocused($focus, equals: conflict.id)
                    .accessibilityActions { choices(conflict) }
            }
        }
        .navigationTitle("Čaka na odločitev")
        .navigationBarTitleDisplayMode(.inline)
        .confirmationDialog(
            deciding?.title ?? "", isPresented: $deciding.isShown, titleVisibility: .visible, presenting: deciding
        ) { conflict in
            choices(conflict)
        } message: { conflict in
            Text("iPhone: \(conflict.summary(of: conflict.local))\nDruga naprava: \(conflict.summary(of: conflict.remote))")
        }
    }

    @ViewBuilder private func choices(_ conflict: DriveConflict) -> some View {
        Button("Obdrži iz iPhona") { decide(conflict, .local) }
        Button("Obdrži z druge naprave") { decide(conflict, .remote) }
        if conflict.canKeepBoth { Button("Obdrži oba seznama") { decide(conflict, .both) } }
    }

    private func decide(_ conflict: DriveConflict, _ choice: DriveConflict.Choice) {
        let index = conflicts.firstIndex(of: conflict) ?? 0
        Task {
            let isDone = await model.resolve(conflict, choice)
            // The row is gone, so its neighbour takes over. An error alert returns focus itself.
            guard isDone else { return }
            focus = conflicts.isEmpty ? Self.empty : conflicts[min(index, conflicts.count - 1)].id
        }
    }
}

private extension Optional where Wrapped == DriveConflict {
    var isShown: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}
