import SwiftUI

/// Google Drive on the sync screen, or why this build does not have it.
struct DriveEntrySection: View {
    @Environment(DriveSyncModel.self) private var model

    var body: some View {
        Section("Google Drive") {
            if model.isAvailable {
                NavigationLink {
                    DriveSyncView()
                } label: {
                    LabeledContent("Sinhronizacija z Google Drive", value: model.summary)
                }
            } else {
                Text("Ta različica aplikacije nima prijave v Google Drive, zato sinhronizira prek mape.")
            }
        }
    }
}
