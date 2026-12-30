import SwiftUI

/// Starts or cancels a download. SwiftUI also offers a swipe action in the VoiceOver Actions rotor.
struct VaultDownloadAction: View {
    let title: VaultTitle
    let model: VaultModel

    var body: some View {
        if model.savedTitle(for: title) == nil {
            if let job = model.jobs[title.id], job.isFailed == false {
                Button("Prekliči prenos", systemImage: "xmark") { model.cancel(title) }
            } else {
                Button("Prenesi za poslušanje", systemImage: "arrow.down.circle") { model.download(title) }
            }
        }
    }
}
