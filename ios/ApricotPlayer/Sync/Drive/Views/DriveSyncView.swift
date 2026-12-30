import SwiftUI

struct DriveSyncView: View {
    @Environment(DriveSyncModel.self) private var model

    var body: some View {
        @Bindable var model = model
        List {
            if let status = model.status {
                DriveStatusSection(status: status)
                DriveManageSection(status: status)
                DriveResetSection(status: status)
            } else {
                DriveConnectSection()
            }
        }
        .navigationTitle("Google Drive")
        .task { await model.refresh() }
        .sheet(isPresented: $model.step.isShown, onDismiss: stepsClosed) {
            NavigationStack { DriveStepsView() }
                .environment(model)
        }
        .alert(model.notice?.title ?? "", item: $model.notice) { _ in
        } message: { notice in
            Text(notice.message)
        }
    }

    private func stepsClosed() { Task { await model.stepsClosed() } }
}

private extension Optional where Wrapped == DriveSyncModel.Step {
    var isShown: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}
