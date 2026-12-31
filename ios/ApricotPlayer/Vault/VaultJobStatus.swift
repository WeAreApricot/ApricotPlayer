import SwiftUI

struct VaultJobStatus: View {
    let phase: VaultJob.Phase

    var body: some View {
        switch phase {
        case .waiting:
            Text("Čaka na konec drugega prenosa")
        case .downloading(let received, let expected) where expected > 0:
            ProgressView(value: min(Double(received), Double(expected)), total: Double(expected)) {
                Text("Prenašanje")
            } currentValueLabel: {
                Text("\(received.formatted(.byteCount(style: .file))) od \(expected.formatted(.byteCount(style: .file)))")
            }
        case .downloading(let received, _):
            ProgressView {
                Text(received > 0 ? "Preneseno: \(received.formatted(.byteCount(style: .file)))" : "Povezovanje z AudioVaultom")
            }
        case .unpacking(let fraction):
            ProgressView("Priprava posnetkov", value: fraction)
        case .paused(let received, _) where received > 0:
            Text("Začasno ustavljeno, preneseno: \(received.formatted(.byteCount(style: .file)))")
        case .paused:
            Text("Začasno ustavljeno. Prenos se bo začel od začetka.")
        case .failed(let error):
            Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
        }
    }
}
