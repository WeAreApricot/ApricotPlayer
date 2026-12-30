import SwiftUI

/// Says why a folder cannot be read and offers both ways out.
struct FolderErrorSection: View {
    let text: String
    let retry: () -> Void
    let choose: () -> Void

    var body: some View {
        Section {
            Text(text)
            Button("Poskusi znova", systemImage: "arrow.clockwise", action: retry)
            Button("Izberi mapo znova", systemImage: "folder.badge.questionmark", action: choose)
        } footer: {
            Text("Ob novi izbiri iste mape se položaji in zaznamki ohranijo.")
        }
    }
}
