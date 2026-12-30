import SwiftUI

/// Favorite or recently played channels, films and episodes of all sources.
struct SavedChannelsView: View {
    let list: SavedChannels
    @Environment(Library.self) private var library
    @State private var recent = RecentChannels.shared
    @State private var store = IPTVStore.shared
    @State private var isClearing = false

    private var tracks: [Track] {
        switch list {
        case .favorites: library.favorites.filter(RecentChannels.isChannel)
        case .recent: recent.tracks
        }
    }

    var body: some View {
        ReturningList(rowIDs: tracks.map(\.id)) { navigator in
            ForEach(tracks) { track in
                row(track)
                    .swipeActions(edge: .leading, allowsFullSwipe: false) {
                        if track.isLive {
                            Button("Povej, kaj je na sporedu", systemImage: "info.circle") { tell(track) }.tint(.blue)
                        }
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button("Odstrani s seznama", systemImage: "trash") {
                            navigator.willRemove(track.id)
                            remove(track)
                        }
                        .tint(.red)
                    }
                    .accessibilityFocused(navigator.focus, equals: track.id)
            }
            if tracks.isEmpty {
                switch list {
                case .favorites:
                    ContentUnavailableView(
                        "Ni priljubljenih kanalov", systemImage: "heart",
                        description: Text("Kanal dodaš z dejanjem Dodaj med priljubljene."))
                case .recent:
                    ContentUnavailableView("Ni nedavno predvajanih kanalov", systemImage: "clock.arrow.circlepath")
                }
            }
        } screen: { (_: String) in
            EmptyView()
        }
        .navigationTitle(list.title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if list == .recent, !tracks.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Počisti nedavne kanale", systemImage: "trash") { isClearing = true }
                }
            }
        }
        .alert("Počistim seznam nedavno predvajanih kanalov?", isPresented: $isClearing) {
            Button("Počisti", role: .destructive) {
                recent.clear()
                BroadcastAnnouncement.post(String(localized: "Seznam nedavnih kanalov je počiščen."))
            }
            Button("Prekliči", role: .cancel) {}
        }
    }

    @ViewBuilder
    private func row(_ track: Track) -> some View {
        // A portal is asked again, so the row itself says when that fails.
        if store.isPortal(track.url) { PreparedChannelRow(track: track) } else { TrackRow(track: track) }
    }

    private func remove(_ track: Track) {
        switch list {
        case .favorites: library.toggleFavorite(track)
        case .recent:
            recent.remove(track)
            BroadcastAnnouncement.post(String(localized: "Odstranjeno iz nedavnih kanalov."))
        }
    }

    private func tell(_ track: Track) {
        Task {
            guard let text = try? await BroadcastNow.text(for: track, streamTitle: nil) else { return }
            BroadcastAnnouncement.post(text)
        }
    }
}
