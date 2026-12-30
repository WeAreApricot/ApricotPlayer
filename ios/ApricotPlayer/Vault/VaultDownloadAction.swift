import SwiftUI

/// Commands for a download in its present state. SwiftUI also offers swipe actions in the VoiceOver Actions rotor.
struct VaultDownloadAction: View {
    let title: VaultTitle
    let model: VaultModel

    var body: some View {
        if model.savedTitle(for: title) == nil {
            switch model.jobs[title.id]?.phase {
            case nil:
                Button("Prenesi za poslušanje", systemImage: "arrow.down.circle") { model.download(title) }
            case .failed:
                Button("Poskusi znova", systemImage: "arrow.clockwise") { model.download(title) }
                Button("Odstrani prenos", systemImage: "xmark", role: .destructive) { model.cancel(title) }
            case .paused:
                Button("Nadaljuj prenos", systemImage: "play") { model.download(title) }
                Button("Prekliči prenos", systemImage: "xmark", role: .destructive) { model.cancel(title) }
            case .downloading:
                Button("Začasno ustavi prenos", systemImage: "pause") { model.pause(title) }
                Button("Prekliči prenos", systemImage: "xmark", role: .destructive) { model.cancel(title) }
            case .waiting, .unpacking:
                Button("Prekliči prenos", systemImage: "xmark", role: .destructive) { model.cancel(title) }
            }
        }
    }
}
