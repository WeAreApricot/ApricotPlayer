import SwiftUI

/// Used space. Rows with a screen open it, so space can be freed there.
struct StorageView: View {
    @Environment(Downloads.self) private var downloads
    @State private var usage: StorageUsage?

    var body: some View {
        ReturningList(rowIDs: ["files", "audioVault", "downloads"]) { (navigator: ListNavigator<Destination?>) in
            if let usage {
                Section {
                    row("Datoteke", "folder", usage.files, .files, id: "files", navigator)
                    row("AudioVault", "audiodescription", usage.audioVault, .audioVault, id: "audioVault", navigator)
                    row("Prenosi", "arrow.down.circle", downloads.usedCapacity, nil, id: "downloads", navigator)
                    size("Posnetki in obdelane datoteke", usage.recordings)
                    size("Knjižnica, seznami in prepisi", usage.data)
                    size("Začasne datoteke", usage.temporary)
                } header: {
                    Text("ApricotPlayer")
                } footer: {
                    Text("Začasne datoteke iOS počisti sam. Posnetke in obdelane datoteke izbrišeš med datotekami v knjižnici.")
                }
                Section("iPhone") {
                    size("Skupaj zaseda ApricotPlayer", usage.files + usage.audioVault + downloads.usedCapacity + usage.recordings + usage.data + usage.temporary)
                    if let free = downloads.availableCapacity { size("Prosto na iPhonu", free) }
                }
            } else {
                ProgressView("Računam prostor")
            }
        } screen: { destination in
            if let destination { destination.screen } else { DownloadsView() }
        }
        .navigationTitle("Prostor")
        .task { usage = await StorageUsage.measure() }
    }

    private func row(_ title: LocalizedStringResource, _ symbol: String, _ bytes: Int64, _ destination: Destination?, id: String,
                     _ navigator: ListNavigator<Destination?>) -> some View {
        OpenRow(title: String(localized: title), symbol: symbol, detail: bytes.formatted(.byteCount(style: .file))) {
            navigator.open(destination, from: id)
        }
        .frame(minHeight: 44)
        .accessibilityFocused(navigator.focus, equals: id)
        .id(id)
    }

    private func size(_ title: LocalizedStringResource, _ bytes: Int64) -> some View {
        LabeledContent { Text(bytes, format: .byteCount(style: .file)) } label: { Text(title) }
    }
}
