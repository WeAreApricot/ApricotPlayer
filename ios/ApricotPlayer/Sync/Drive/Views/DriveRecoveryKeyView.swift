import SwiftUI

struct DriveRecoveryKeyView: View {
    @Environment(DriveSyncModel.self) private var model
    @State private var key: String?

    var body: some View {
        List {
            if let key {
                DriveRecoveryKeySection(key: key)
            } else {
                Text("Ta iPhone nima obnovitvenega ključa. Prikazan je na napravi, ki je nazadnje nastavila geslo.")
            }
        }
        .navigationTitle("Obnovitveni ključ")
        .navigationBarTitleDisplayMode(.inline)
        .task { key = await model.recoveryKey() }
        .onDisappear { key = nil }
    }
}
