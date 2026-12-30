import SwiftUI

struct PodcastFeedSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let feed: PodcastFeed
    let store: PodcastStore
    @State private var category: String
    @State private var notifies: Bool
    @State private var downloadsAutomatically: Bool

    init(feed: PodcastFeed, store: PodcastStore) {
        self.feed = feed
        self.store = store
        _category = State(initialValue: feed.category)
        _notifies = State(initialValue: feed.notifies)
        _downloadsAutomatically = State(initialValue: feed.downloadsAutomatically)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Kategorija") {
                    TextField("Kategorija", text: $category)
                    PodcastCategorySuggestions(categories: store.categories, selection: $category)
                }
                Section {
                    Toggle("Obveščaj o novih epizodah", isOn: $notifies)
                    Toggle("Samodejno prenesi nove epizode", isOn: $downloadsAutomatically)
                } footer: {
                    if !store.library.notificationsEnabled {
                        Text("Obvestila za vse podkaste so zdaj izklopljena. Vklopiš jih v možnostih na zaslonu Podkasti.")
                    }
                }
                Section("Naslov vira") {
                    Text(feed.url.absoluteString).textSelection(.enabled)
                }
            }
            .navigationTitle(feed.title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Prekliči", systemImage: "xmark", role: .cancel) { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Shrani", systemImage: "checkmark", action: save)
                }
            }
        }
    }

    private func save() {
        store.updateFeed(feed.id, category: category, notifies: notifies, downloadsAutomatically: downloadsAutomatically)
        dismiss()
    }
}
