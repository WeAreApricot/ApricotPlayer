import SwiftUI

/// Root of the downloads tab. The parent supplies the `NavigationStack`.
struct DownloadsView: View {
    @Environment(Downloads.self) private var downloads
    @AccessibilityFocusState private var focus: DownloadFocus?
    @State private var pendingRemoval: DownloadRecord?
    @State private var pendingAuthorization: DownloadRecord?

    var body: some View {
        List {
            if let message = downloads.message {
                Section("Obvestilo") {
                    Text(message)
                    Button("Skrij obvestilo", action: dismissMessage)
                }
            }
            if downloads.records.isEmpty {
                ContentUnavailableView(
                    "Ni prenosov", systemImage: "arrow.down.circle",
                    description: Text("Pri epizodi ali neposredni povezavi izberi Prenesi.")
                )
                .accessibilityFocused($focus, equals: .empty)
            } else {
                DownloadStatusSection(
                    title: "V teku", records: downloads.active, focus: $focus,
                    authorize: askToAuthorize, remove: remove
                )
                DownloadStatusSection(
                    title: "Potrebno ukrepanje", records: downloads.attention, focus: $focus,
                    authorize: askToAuthorize, remove: remove
                )
                if downloads.completed.isEmpty == false {
                    Section("Na napravi") {
                        ForEach(downloads.completed) { record in
                            DownloadedTrackRow(record: record) { pendingRemoval = record }
                                .accessibilityFocused($focus, equals: .row(record.id))
                        }
                    }
                }
                DownloadStorageSection(removeAll: removeAll)
            }
        }
        .navigationTitle("Prenosi")
        .onAppear(perform: downloads.refresh)
        .confirmationDialog("Odstranim prenos?", item: $pendingRemoval, titleVisibility: .visible) { record in
            Button("Odstrani prenos", role: .destructive) { remove(record) }
        } message: { record in
            Text("\(record.track.title). Knjižnica, položaj in zaznamki ostanejo ohranjeni.")
        }
        .confirmationDialog("Smeš shraniti ta tok?", item: $pendingAuthorization, titleVisibility: .visible) { record in
            Button("Da, prenesi") { authorize(record) }
        } message: { _ in
            Text("Nadaljuj le, če ponudnik ali lastnik vsebine dovoli kopijo za poslušanje brez povezave.")
        }
    }

    private var visibleIDs: [UUID] {
        (downloads.active + downloads.attention + downloads.completed).map(\.id)
    }

    private func dismissMessage() { downloads.message = nil }

    private func askToAuthorize(_ record: DownloadRecord) { pendingAuthorization = record }

    private func authorize(_ record: DownloadRecord) {
        downloads.authorizeHLS(record.id)
        focus = .row(record.id)
    }

    private func remove(_ record: DownloadRecord) {
        let next = DownloadFocus.afterRemoving([record.id], from: visibleIDs)
        downloads.remove(record.id)
        focus = next
    }

    private func removeAll() {
        let next = DownloadFocus.afterRemoving(Set(downloads.completed.map(\.id)), from: visibleIDs)
        downloads.removeCompleted()
        focus = next
    }
}
