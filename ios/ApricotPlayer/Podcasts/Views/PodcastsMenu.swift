import SwiftUI

struct PodcastsMenu: View {
    let store: PodcastStore
    @Binding var category: String
    let refresh: () -> Void
    let importFile: () -> Void
    let exportFile: (PodcastExchangeFormat) -> Void

    var body: some View {
        Menu("Možnosti podkastov", systemImage: "ellipsis") {
            Button("Osveži vse", systemImage: "arrow.clockwise", action: refresh)
                .disabled(store.feeds.isEmpty)
            if !store.categories.isEmpty {
                Picker("Kategorija", selection: $category) {
                    Text("Vse kategorije").tag("")
                    ForEach(store.categories, id: \.self) { Text($0).tag($0) }
                }
                .pickerStyle(.menu)
            }
            Toggle("Osveži ob zagonu aplikacije", systemImage: "power", isOn: refreshesOnLaunch)
            Section("Prenos naročnin") {
                Button("Uvozi naročnine", systemImage: "square.and.arrow.down", action: importFile)
                Button("Izvozi OPML", systemImage: "square.and.arrow.up") { exportFile(.opml) }
                    .disabled(store.feeds.isEmpty)
                Button("Izvozi za ApricotPlayer na računalniku", systemImage: "desktopcomputer") { exportFile(.desktop) }
                    .disabled(store.feeds.isEmpty)
            }
        }
    }

    private var refreshesOnLaunch: Binding<Bool> {
        Binding { store.library.refreshesOnLaunch ?? false } set: { store.setRefreshesOnLaunch($0) }
    }
}
