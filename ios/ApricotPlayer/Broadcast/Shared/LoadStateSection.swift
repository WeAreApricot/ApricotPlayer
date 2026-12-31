import SwiftUI

/// Loading, a failure with a way to repeat it, or an empty result.
struct LoadStateSection: View {
    let phase: LoadPhase
    let isEmpty: Bool
    let emptyText: LocalizedStringKey
    let retry: () async -> Void

    var body: some View {
        switch phase {
        case .idle, .loading:
            if isEmpty { ProgressView("Nalaganje …").frame(maxWidth: .infinity) }
        case .failed(let message):
            Section {
                Label(message, systemImage: "exclamationmark.triangle")
                Button("Poskusi znova", systemImage: "arrow.clockwise") { Task { await retry() } }
            } footer: {
                if !isEmpty { Text("Prikazani so zadnji uspešno naloženi podatki.") }
            }
        case .loaded:
            if isEmpty { ContentUnavailableView(emptyText, systemImage: "magnifyingglass") }
        }
    }
}
