import SwiftUI

/// The name of a title and, when there is something to say, its state on this device.
struct VaultTitleLabel: View {
    let title: VaultTitle
    let model: VaultModel

    var body: some View {
        VStack(alignment: .leading) {
            Text(title.name)
            if let status {
                Text(status)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var status: LocalizedStringKey? {
        if model.savedTitle(for: title) != nil { return "Na napravi" }
        return switch model.jobs[title.id]?.phase {
        case .waiting: "Čaka na prenos"
        case .downloading: "Prenašanje"
        case .paused: "Prenos je začasno ustavljen"
        case .unpacking: "Priprava posnetkov"
        case .failed: "Prenos ni uspel"
        case nil: nil
        }
    }
}
