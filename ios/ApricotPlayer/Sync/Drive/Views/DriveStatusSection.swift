import SwiftUI

struct DriveStatusSection: View {
    @Environment(DriveSyncModel.self) private var model
    let status: DriveStatus

    var body: some View {
        Section {
            LabeledContent("Stanje", value: model.summary)
            if let date = status.state.last {
                LabeledContent("Zadnjič končano") {
                    Text(date, format: .dateTime.day().month().year().hour().minute())
                }
            }
            if let failure = model.failure {
                Label(failure.localizedDescription, systemImage: "exclamationmark.triangle")
            }
            // One button, so VoiceOver stays on it while the sync runs.
            Button(action: syncOrCancel) {
                if model.isWorking {
                    Label("Prekliči sinhronizacijo", systemImage: "xmark.circle")
                } else {
                    Label("Sinhroniziraj zdaj", systemImage: "arrow.triangle.2.circlepath")
                }
            }
            if model.failure == .locked {
                Button("Vnesi novo geslo", systemImage: "key", action: unlock)
            }
            if model.failure == .signIn || model.failure == .forbidden {
                DriveSignInButton(title: "Prijavi se znova")
            }
        } footer: {
            if status.isPending {
                Text("Na računalniku odpri Sinhronizacija in varnostne kopije, Naprave in odobri ta iPhone. Nato tukaj izberi Sinhroniziraj zdaj.")
            }
        }
    }

    private func syncOrCancel() {
        if model.isWorking { model.cancel() } else { Task { await model.syncNow() } }
    }

    private func unlock() { model.step = .unlock }
}
