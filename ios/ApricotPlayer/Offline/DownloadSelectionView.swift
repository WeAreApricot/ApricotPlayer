import SwiftUI

/// Chooses several saved copies, of one podcast or of all, to play or remove them.
struct DownloadSelectionView: View {
    @Environment(Downloads.self) private var downloads
    @Environment(Player.self) private var player
    let title: String
    /// `nil` shows every saved copy.
    let group: DownloadGroup.ID?
    @State private var selected: Set<UUID> = []
    @State private var isConfirming = false
    @AccessibilityFocusState private var focus: DownloadFocus?

    var body: some View {
        let records = records
        let chosen = records.filter { selected.contains($0.id) }
        List {
            if records.isEmpty {
                ContentUnavailableView("Ni prenesenih datotek", systemImage: "arrow.down.circle")
                    .accessibilityFocused($focus, equals: .empty)
            } else {
                Section {
                    ForEach(records) { record in
                        DownloadSelectionRow(record: record, isSelected: selected.contains(record.id)) {
                            selected.formSymmetricDifference([record.id])
                        }
                        .accessibilityFocused($focus, equals: .row(record.id))
                    }
                } header: {
                    Text(DownloadText.summary(records))
                }
            }
        }
        .navigationTitle(title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button(chosen.count == records.count ? "Počisti izbor" : "Izberi vse") {
                    selected = chosen.count == records.count ? [] : Set(records.map(\.id))
                }
                .disabled(records.isEmpty)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Button("Predvajaj izbrano", systemImage: "play") { player.playAll(chosen.map(\.track)) }
                    .disabled(chosen.isEmpty)
                    .accessibilityValue(DownloadText.files(chosen.count))
                Spacer()
                Button("Odstrani izbrano", systemImage: "trash", role: .destructive) { isConfirming = true }
                    .disabled(chosen.isEmpty)
                    .accessibilityValue(DownloadText.summary(chosen))
            }
        }
        .alert("Odstranim izbrane prenose?", isPresented: $isConfirming) {
            Button("Odstrani", role: .destructive) { remove(chosen) }
            Button("Prekliči", role: .cancel) { }
        } message: {
            Text("Izbrano: \(DownloadText.summary(chosen)). Položaji in zaznamki ostanejo ohranjeni.")
        }
    }

    private var records: [DownloadRecord] {
        guard let group else { return downloads.completed }
        return DownloadGroup.groups(downloads.completed).first { $0.id == group }?.records ?? []
    }

    private func remove(_ chosen: [DownloadRecord]) {
        let ids = Set(chosen.map(\.id))
        let next = DownloadFocus.afterRemoving(ids, from: records.map(\.id))
        let count = downloads.remove(ids)
        guard count > 0 else { return }
        selected.subtract(ids)
        focus = next
        BroadcastAnnouncement.post(DownloadText.removed(count))
    }
}
