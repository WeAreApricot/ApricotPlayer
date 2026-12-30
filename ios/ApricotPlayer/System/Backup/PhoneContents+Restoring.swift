import Foundation

extension PhoneContents {
    /// What the phone has after a restore: the backup, with the private items that are on the phone now and that no backup holds.
    func keepingPrivateItems(of current: PhoneContents) -> PhoneContents {
        let privacy = BackupPrivacy(current.podcasts)
        var result = self

        func merge(_ saved: [Track], _ now: [Track]) -> [Track] {
            Self.merge(saved, keeping: now, id: \.id, isPrivate: privacy.isPrivate)
        }
        result.library.tracks = merge(library.tracks, current.library.tracks)
        result.library.favorites = merge(library.favorites, current.library.favorites)
        result.library.later = merge(library.later, current.library.later)
        result.library.history = merge(library.history, current.library.history)
        result.library.bookmarks = Self.merge(library.bookmarks, keeping: current.library.bookmarks, id: \.id.uuidString) { privacy.isPrivate($0.track) }
        for index in result.library.playlists.indices {
            let playlist = result.library.playlists[index]
            guard let now = current.library.playlists.first(where: { $0.id == playlist.id }) else { continue }
            result.library.playlists[index].tracks = merge(playlist.tracks, now.tracks)
        }
        if result.library.last == nil, let last = current.library.last, privacy.isPrivate(last) { result.library.last = last }

        let privateIDs = Set((current.library.tracks + current.library.favorites + current.library.later + current.library.history
            + current.library.playlists.flatMap(\.tracks) + current.library.bookmarks.map(\.track)).filter(privacy.isPrivate).map(\.id))
        func isPrivate(_ id: String) -> Bool { privateIDs.contains(id) || privacy.isPrivate(id: id) }
        result.library.positions.merge(current.library.positions.filter { isPrivate($0.key) }) { saved, _ in saved }
        result.library.counts.merge(current.library.counts.filter { isPrivate($0.key) }) { saved, _ in saved }

        let feeds = Dictionary(current.podcasts.feeds.map { ($0.id, $0) }) { first, _ in first }
        result.podcasts.feeds = podcasts.feeds.map { feed in feeds[feed.id].map(feed.fillingAddresses) ?? feed }
        let restored = Set(result.podcasts.feeds.map(\.id))
        result.podcasts.feeds += current.podcasts.feeds.filter { !restored.contains($0.id) && privacy.isPrivate($0) }
        let episodes = Set(result.podcasts.feeds.flatMap(\.episodes).map(\.id))
        result.podcasts.pendingDownloads = current.podcasts.pendingDownloads.filter(episodes.contains)

        for list in [\RadioLibrary.favorites, \.myStations, \.recent] {
            result.radio[keyPath: list] = Self.merge(radio[keyPath: list], keeping: current.radio[keyPath: list], id: \.id, isPrivate: privacy.isPrivate)
        }
        return result
    }

    /// The saved order and rows, with private rows behind the row they follow now.
    private static func merge<Row>(_ saved: [Row], keeping current: [Row], id: (Row) -> String, isPrivate: (Row) -> Bool) -> [Row] {
        guard current.contains(where: isPrivate) else { return saved }
        // One recording can be in a playlist more than once.
        var rows = Dictionary(grouping: saved, by: id)
        let mixed = weave(current, into: saved.map(id), key: { isPrivate($0) ? nil : id($0) }, make: { rows[$0]?.first })
        return mixed.map { row in
            guard !isPrivate(row), let same = rows[id(row)], let next = same.first else { return row }
            if same.count > 1 { rows[id(row)] = Array(same.dropFirst()) }
            return next
        }
    }
}

private extension PodcastFeed {
    /// Takes back addresses the backup left out, so episodes play before the next refresh.
    func fillingAddresses(from current: PodcastFeed) -> PodcastFeed {
        var copy = self
        copy.artwork = artwork ?? current.artwork
        // The login in the Keychain belongs to the phone, not to the backup.
        copy.hasLogin = current.hasLogin
        let known = Dictionary(current.episodes.map { ($0.id, $0) }) { first, _ in first }
        for index in copy.episodes.indices where copy.episodes[index].mediaURL == nil {
            guard let episode = known[copy.episodes[index].id] else { continue }
            copy.episodes[index].mediaURL = episode.mediaURL
            copy.episodes[index].artwork = copy.episodes[index].artwork ?? episode.artwork
        }
        return copy
    }
}
