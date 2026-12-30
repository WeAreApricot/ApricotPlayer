import SwiftUI

struct PodcastsMenu: View {
    let store: PodcastStore
    @Binding var category: String
    let refresh: () -> Void
    let importFile: () -> Void
    let exportFile: (PodcastExchangeFormat) -> Void
    @Binding var failure: String?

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
            Button(store.library.notificationsEnabled ? "Izklopi obvestila o novih epizodah" : "Vklopi obvestila o novih epizodah",
                   systemImage: store.library.notificationsEnabled ? "bell.slash" : "bell", action: toggleNotifications)
            Section("Prenos naročnin") {
                Button("Uvozi naročnine", systemImage: "square.and.arrow.down", action: importFile)
                Button("Izvozi OPML", systemImage: "square.and.arrow.up") { exportFile(.opml) }
                    .disabled(store.feeds.isEmpty)
                Button("Izvozi za ApricotPlayer na računalniku", systemImage: "desktopcomputer") { exportFile(.desktop) }
                    .disabled(store.feeds.isEmpty)
            }
        }
    }

    private func toggleNotifications() {
        Task {
            let enable = !store.library.notificationsEnabled
            do {
                try await store.setNotificationsEnabled(enable)
                PodcastSpeech.announce(enable ? String(localized: "Obvestila so vklopljena") : String(localized: "Obvestila so izklopljena"))
            } catch {
                failure = error.localizedDescription
            }
        }
    }
}
