import SwiftUI

/// Shows one result with the row its own screen uses, so its actions are the same everywhere.
struct SearchRow: View {
    @Environment(Library.self) private var library
    @Environment(Player.self) private var player
    @Environment(Downloads.self) private var downloads
    let hit: SearchHit
    let rowID: String
    let navigator: ListNavigator<SearchRoute>
    @State private var errorMessage: String?
    private let podcasts = PodcastStore.shared
    private let radio = RadioStore.shared

    var body: some View {
        content
            .errorAlert($errorMessage)
            .accessibilityFocused(navigator.focus, equals: rowID)
            .id(rowID)
    }

    @ViewBuilder private var content: some View {
        switch hit {
        case .track(let track): TrackRow(track: track)
        case .playlist(let id):
            if let playlist = library.playlists.first(where: { $0.id == id }) {
                OpenRow(title: playlist.name, symbol: "music.note.list", detail: PlaylistText.summary(playlist.tracks)) {
                    navigator.open(.playlist(id), from: rowID)
                }
            }
        case .bookmark(let id):
            if let mark = library.bookmarks.first(where: { $0.id == id }) { bookmark(mark) }
        case .feed(let id):
            if let feed = podcasts.feed(id) {
                OpenRow(title: feed.title, symbol: "mic", detail: feed.author) { navigator.open(.feed(id), from: rowID) }
            }
        case .episode(let id):
            if let context = podcasts.context(of: id) {
                PodcastEpisodeRow(context: context, showsFeed: true, isDownloaded: downloads.items.contains { $0.id == id }, store: podcasts) {
                    navigator.open(.episode(context), from: rowID)
                }
            }
        case .station(let station): row(of: station)
        case .channel(let channel, let source):
            let session = IPTVStore.shared.session(for: source)
            ChannelRow(channel: channel, source: source, programmes: session.guide.nowNext(channel.guideID, at: .now)) {
                navigator.open(.channel($0, source), from: rowID)
            }
            .task(id: source) { await session.openSaved() }
        case .podcast(let podcast):
            let isSubscribed = podcasts.feed(podcast.id) != nil
            PodcastDirectoryRow(podcast: podcast, isSubscribed: isSubscribed) {
                navigator.open(isSubscribed ? .feed(podcast.id) : .podcast(podcast), from: rowID)
            } subscribe: {
                subscribe(to: podcast)
            }
        case .vault(let title):
            OpenRow(title: title.name, symbol: "audiodescription",
                    detail: title.category == .movies ? String(localized: "Film") : String(localized: "Serija")) {
                navigator.open(.vault(title), from: rowID)
            }
        }
    }

    private func bookmark(_ mark: Bookmark) -> some View {
        Button { player.play(mark.track, at: mark.seconds) } label: {
            VStack(alignment: .leading) {
                Text(mark.name)
                if mark.name != mark.track.title { Text(mark.track.title).font(.subheadline) }
                Text(PlaybackTime.clock(mark.seconds))
                    .accessibilityLabel(PlaybackTime.spoken(mark.seconds))
                    .font(.subheadline).foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
        }
        .tint(.primary)
        .accessibilityHint("Predvaja od zaznamka")
    }

    @ViewBuilder private func row(of station: Station) -> some View {
        if let track = station.track(showsQuality: true) {
            StationRow(row: StationRowItem(station: station, track: track), isFavorite: radio.isFavorite(station)) {
                do {
                    let isAdded = try radio.toggleFavorite(station)
                    BroadcastAnnouncement.post(isAdded ? String(localized: "Dodano med priljubljene postaje.") : String(localized: "Odstranjeno iz priljubljenih postaj."))
                } catch {
                    errorMessage = error.localizedDescription
                }
            } showDetails: {
                navigator.open(.station(station.id), from: rowID)
            }
        }
    }

    private func subscribe(to podcast: DirectoryPodcast) {
        Task {
            do {
                let feed = try await podcasts.subscribe(to: podcast.feedURL.absoluteString)
                PodcastSpeech.announce(String(localized: "Naročeno: \(feed.title)"))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }
}
