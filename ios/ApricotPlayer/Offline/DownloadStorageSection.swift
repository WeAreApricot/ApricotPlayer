import SwiftUI

struct DownloadStorageSection: View {
    @Environment(Downloads.self) private var downloads
    let removeAll: () -> Void
    @State private var available: Int64?
    @State private var isConfirming = false

    var body: some View {
        Section("Prostor") {
            LabeledContent("Prenosi zasedajo", value: downloads.usedCapacity, format: .byteCount(style: .file))
            if let available {
                LabeledContent("Prosto na napravi", value: available, format: .byteCount(style: .file))
            }
            if downloads.items.isEmpty == false {
                Button("Odstrani vse prenesene datoteke", role: .destructive, action: confirm)
                    .confirmationDialog(
                        "Odstranim vse prenesene datoteke?", isPresented: $isConfirming, titleVisibility: .visible
                    ) {
                        Button("Odstrani vse", role: .destructive, action: removeAll)
                    } message: {
                        Text("Knjižnica, položaji in zaznamki ostanejo ohranjeni.")
                    }
            }
        }
        // Free space is read when the saved size changes, not with every progress report.
        .task(id: downloads.usedCapacity, readAvailable)
    }

    private func confirm() { isConfirming = true }
    private func readAvailable() async { available = downloads.availableCapacity }
}
