import SwiftUI

struct PodcastFeedSettingsView: View {
    @Environment(\.dismiss) private var dismiss
    let feed: PodcastFeed
    let store: PodcastStore
    @State private var draft: PodcastFeed
    @State private var user = ""
    @State private var password = ""
    @State private var errorMessage: String?

    init(feed: PodcastFeed, store: PodcastStore) {
        self.feed = feed
        self.store = store
        _draft = State(initialValue: feed)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Kategorija") {
                    TextField("Kategorija", text: $draft.category)
                    PodcastCategorySuggestions(categories: store.categories, selection: $draft.category)
                }
                Section {
                    Toggle("Obveščaj o novih epizodah", isOn: $draft.notifies)
                } footer: {
                    if !store.library.notificationsEnabled {
                        Text("Nove epizode so vidne v Obvestilih. Sistemska obvestila vklopiš v možnostih na zaslonu Obvestila.")
                    }
                }
                Section {
                    Toggle("Samodejno prenesi nove epizode", isOn: $draft.downloadsAutomatically)
                    if draft.downloadsAutomatically {
                        Picker("Ohrani prenesene", selection: $draft.downloads.keepsLast) {
                            ForEach(PodcastDownloadRule.keepChoices, id: \.self) { count in
                                if count == 0 { Text("Vse") } else { Text(PodcastText.lastEpisodes(count)) }
                            }
                        }
                        Toggle("Samo prek omrežja Wi-Fi", isOn: $draft.downloads.wifiOnly)
                    }
                    Toggle("Po poslušanju odstrani prenos", isOn: $draft.downloads.deletesAfterListening)
                } header: {
                    Text("Prenosi")
                } footer: {
                    Text("Odstrani se samo datoteka. Epizoda, položaj in zaznamki ostanejo. Prenosov, ki jih začneš sam, omejitev števila ne odstrani.")
                }
                PodcastPlaybackSection(rule: $draft.playbackRule)
                Section {
                    if draft.hasLogin == true {
                        Text("Prijava je shranjena v Keychainu tega iPhona.")
                        Button("Odstrani prijavo", systemImage: "key.slash", role: .destructive, action: removeLogin)
                    }
                    PodcastLoginFields(user: $user, password: $password)
                } header: {
                    Text("Prijava v zasebni vir")
                } footer: {
                    Text("Izpolni samo, če vir zahteva uporabniško ime in geslo.")
                }
                if let errorMessage { Label(errorMessage, systemImage: "exclamationmark.triangle") }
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

    private func removeLogin() {
        do {
            try store.removeLogin(feedID: feed.id)
            draft.hasLogin = nil
            PodcastSpeech.announce(String(localized: "Prijava je odstranjena"))
        } catch {
            show(error)
        }
    }

    private func save() {
        do {
            if !user.isEmpty { try store.setLogin(PodcastLogin(user: user, password: password), feedID: feed.id) }
        } catch {
            show(error)
            return
        }
        // Only the user's choices; a refresh may have changed the episodes meanwhile.
        store.configure(feed.id) {
            $0.category = draft.category
            $0.notifies = draft.notifies
            $0.downloadsAutomatically = draft.downloadsAutomatically
            $0.downloads = draft.downloads
            $0.playbackRule = draft.playbackRule
        }
        dismiss()
    }

    private func show(_ error: any Error) {
        errorMessage = error.localizedDescription
        PodcastSpeech.announce(error.localizedDescription)
    }
}
