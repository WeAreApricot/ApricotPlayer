import Foundation

@MainActor
extension PhoneData {
    init(
        library: Library, feeds: [PodcastFeed] = PodcastStore.shared.feeds,
        formerLoginFeeds: Set<String> = PodcastStore.shared.library.formerLoginFeeds ?? []
    ) {
        tracks = library.tracks
        // Subscription-only episodes are absent from Library, even after playback
        // when history is disabled. Only the mapping is needed, never the audio.
        self.feeds = Dictionary(feeds.map { ($0.id, $0.hasLogin == true) }, uniquingKeysWith: { $0 || $1 })
        for id in formerLoginFeeds { self.feeds[id] = true }
        for feed in feeds {
            tracks.append(contentsOf: feed.episodes.compactMap { feed.track(for: $0) })
        }
        favorites = library.favorites
        later = library.later
        history = library.history
        playlists = library.playlists.map { PhonePlaylist(id: $0.id, name: $0.name, tracks: $0.tracks) }
        bookmarks = library.bookmarks.map {
            PhoneBookmark(id: $0.id, track: $0.track, seconds: $0.seconds, name: $0.name)
        }
        positions = library.positions
        keepsHistory = library.keepsHistory
    }

    /// Throws when the podcasts could not be read. Without them nothing tells which episodes are
    /// private, and their positions would look deleted.
    static func requirePodcasts(in store: PodcastStore = .shared) async throws {
        await store.load()
        if store.feeds.isEmpty, store.storageMessage != nil { throw PodcastStorageError.unreadable }
    }

    /// Saves at once: the sync state written next relies on it.
    /// Each assignment is saved by the library, so equal lists are left alone.
    /// `library.tracks` holds the user's own sources and is never changed.
    func write(to library: Library) throws {
        let current = PhoneData(library: library)
        let originalPlaylists = library.playlists
        let originalBookmarks = library.bookmarks
        if favorites != current.favorites { library.favorites = favorites }
        if later != current.later { library.later = later }
        if history != current.history { library.history = history }
        if positions != current.positions { library.positions = positions }
        if playlists != current.playlists {
            let existing = Dictionary(
                zip(current.playlists, library.playlists).map { ($0.id, ($0, $1)) },
                uniquingKeysWith: { first, _ in first }
            )
            library.playlists = playlists.map { playlist in
                if let (copy, original) = existing[playlist.id], copy == playlist { return original }
                return Playlist(id: playlist.id, name: playlist.name, tracks: playlist.tracks)
            }
        }
        if bookmarks != current.bookmarks {
            let existing = Dictionary(
                zip(current.bookmarks, library.bookmarks).map { ($0.id, ($0, $1)) },
                uniquingKeysWith: { first, _ in first }
            )
            library.bookmarks = bookmarks.map { bookmark in
                if let (copy, original) = existing[bookmark.id], copy == bookmark { return original }
                return Bookmark(
                    id: bookmark.id, track: bookmark.track, seconds: bookmark.seconds, name: bookmark.name
                )
            }
        }
        do { try library.saveNow() }
        catch {
            library.favorites = current.favorites
            library.later = current.later
            library.history = current.history
            library.positions = current.positions
            library.playlists = originalPlaylists
            library.bookmarks = originalBookmarks
            throw error
        }
    }
}
