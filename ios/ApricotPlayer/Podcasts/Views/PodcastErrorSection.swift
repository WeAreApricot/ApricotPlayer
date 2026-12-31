import SwiftUI

/// A persistent error that braille users can reread, with its remedy beside it.
struct PodcastErrorSection: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        Section {
            Label(message, systemImage: "exclamationmark.triangle")
            Button("Poskusi znova", systemImage: "arrow.clockwise", action: retry)
        }
    }
}
