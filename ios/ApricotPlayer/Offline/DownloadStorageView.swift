import SwiftUI

/// How much space the downloads take, by podcast, and how much the automatic ones may take.
struct DownloadStorageView: View {
    private enum Removal: String, Identifiable {
        case played, all
        var id: Self { self }
    }

    @Environment(Downloads.self) private var downloads
    @AppStorage(DownloadLimit.key) private var limit = 0
    @State private var available: Int64?
    @State private var removal: Removal?
    private let podcasts = PodcastStore.shared

    var body: some View {
        let groups = DownloadGroup.groups(downloads.completed)
        let played = playedRecords
        ReturningList(rowIDs: groups.map(\.id) + ["limit"]) { (navigator: ListNavigator<String>) in
            Section {
                LabeledContent("Prenosi zasedajo", value: DownloadText.size(downloads.usedCapacity))
                if let available { LabeledContent("Prosto na napravi", value: DownloadText.size(available)) }
            }
            if !groups.isEmpty {
                Section("Po podkastih") {
                    ForEach(groups) { group in
                        OpenRow(title: group.title, symbol: group.id == DownloadGroup.other ? "music.note" : "mic",
                                detail: DownloadText.summary(group.records)) {
                            navigator.open(group.id, from: group.id)
                        }
                        .frame(minHeight: 44)
                        .accessibilityFocused(navigator.focus, equals: group.id)
                        .id(group.id)
                    }
                }
            }
            Section {
                Picker("Največ prostora", selection: $limit) {
                    ForEach(DownloadLimit.choices, id: \.self) { choice in
                        if choice == 0 { Text("Brez omejitve") } else { Text("\(choice) GB") }
                    }
                }
                .accessibilityFocused(navigator.focus, equals: "limit")
                .id("limit")
                let waiting = podcasts.library.pendingDownloads.count
                if waiting > 0 { Text("Na prostor ali prenos čaka: \(PodcastText.episodes(waiting))") }
            } header: {
                Text("Samodejni prenosi")
            } footer: {
                Text("Ko je prostor porabljen, novi samodejni prenosi počakajo. Prenosi, ki jih začneš sam, niso omejeni.")
            }
            if !groups.isEmpty {
                Section {
                    if !played.isEmpty {
                        Button("Odstrani poslušane epizode", role: .destructive) { removal = .played }
                            .accessibilityValue(DownloadText.summary(played))
                    }
                    Button("Odstrani vse prenesene datoteke", role: .destructive) { removal = .all }
                }
            }
        } screen: { id in
            DownloadSelectionView(title: groups.first { $0.id == id }?.title ?? String(localized: "Prenosi"), group: id)
        }
        .navigationTitle("Prostor")
        .navigationBarTitleDisplayMode(.inline)
        .alert(removal == .played ? "Odstranim poslušane epizode?" : "Odstranim vse prenesene datoteke?",
               item: $removal) { removal in
            Button("Odstrani", role: .destructive) { remove(removal) }
            Button("Prekliči", role: .cancel) { }
        } message: { removal in
            Text("Odstranjeno bo: \(DownloadText.summary(removal == .played ? played : downloads.completed)). Knjižnica, položaji in zaznamki ostanejo ohranjeni.")
        }
        .task { await podcasts.load() }
        // Free space is read when the saved size changes, not with every progress report.
        .task(id: downloads.usedCapacity) { available = downloads.availableCapacity }
        .onChange(of: limit) { AutomaticDownloads.shared.startWaiting() }
    }

    private var playedRecords: [DownloadRecord] {
        let played = Set(podcasts.feeds.lazy.flatMap(\.episodes).filter(\.isPlayed).map(\.id))
        return downloads.completed.filter { played.contains($0.track.id) }
    }

    private func remove(_ removal: Removal) {
        let records = removal == .played ? playedRecords : downloads.completed
        let count = downloads.remove(Set(records.map(\.id)))
        if count > 0 { BroadcastAnnouncement.post(DownloadText.removed(count)) }
    }
}
