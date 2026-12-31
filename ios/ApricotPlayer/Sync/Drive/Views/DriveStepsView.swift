import SwiftUI

/// The steps of connecting, one after another in the same sheet.
struct DriveStepsView: View {
    @Environment(DriveSyncModel.self) private var model
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Group {
            switch model.step {
            case .secret(let cloud): DriveSecretStep(cloud: cloud)
            case .unlock: DriveSecretStep(cloud: nil)
            case .merge:
                if let merge = model.firstMerge { DriveMergeStep(merge: merge) }
            case .finished(let key): DriveFinishedStep(key: key)
            case nil: EmptyView()
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled()
        .toolbar {
            if case .finished = model.step {
                ToolbarItem(placement: .confirmationAction) { Button("Končaj") { dismiss() } }
            } else {
                ToolbarItem(placement: .cancellationAction) { Button("Prekliči", role: .cancel, action: cancel) }
            }
        }
    }

    private func cancel() {
        model.cancel()
        dismiss()
    }
}
