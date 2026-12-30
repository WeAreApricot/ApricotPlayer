import Foundation

extension PhoneContents {
    /// The part that may leave the phone, and the number of left out items.
    /// It is also used on a file that is being restored, because anyone could have changed it.
    func withoutPrivateItems() -> (contents: PhoneContents, omitted: Int) {
        let privacy = BackupPrivacy(podcasts)
        var copy = self
        var omitted = Set<String>()

        func keep(_ tracks: [Track]) -> [Track] {
            tracks.filter { track in
                guard privacy.isPrivate(track) else { return true }
                omitted.insert("track:" + track.id)
                return false
            }.map(Self.withoutPrivateArtwork)
        }
        func isPublic(_ id: String) -> Bool { !privacy.isPrivate(id: id) && !omitted.contains("track:" + id) }

        copy.library.tracks = keep(library.tracks)
        copy.library.favorites = keep(library.favorites)
        copy.library.later = keep(library.later)
        copy.library.history = keep(library.history)
        copy.library.last = library.last.flatMap { keep([$0]).first }
        copy.library.bookmarks = library.bookmarks.compactMap { bookmark in
            guard let track = keep([bookmark.track]).first else { return nil }
            var bookmark = bookmark
            bookmark.track = track
            if AddressPrivacy.isPrivate(text: bookmark.name) { bookmark.name = track.title }
            return bookmark
        }
        for index in copy.library.playlists.indices {
            copy.library.playlists[index].tracks = keep(copy.library.playlists[index].tracks)
        }
        copy.library.positions = library.positions.filter { isPublic($0.key) }
        copy.library.counts = library.counts.filter { isPublic($0.key) }
        copy.library.listening = library.listening?.filter(isPublic)

        copy.podcasts.pendingDownloads = []
        copy.podcasts.feeds = podcasts.feeds.compactMap { feed in
            guard !privacy.isPrivate(feed) else {
                omitted.insert("feed:" + feed.id)
                return nil
            }
            return feed.withoutPrivateAddresses(isPersonal: privacy.loginFeeds.contains(feed.id))
        }
        copy.podcasts.formerLoginFeeds = podcasts.formerLoginFeeds?.filter {
            !privacy.isPrivate(feedID: $0) && !omitted.contains("feed:" + $0)
        }

        func keep(_ stations: [Station]) -> [Station] {
            stations.filter { station in
                guard privacy.isPrivate(station) else { return true }
                omitted.insert("track:radio:" + station.id)
                return false
            }
        }
        copy.radio.favorites = keep(radio.favorites)
        copy.radio.myStations = keep(radio.myStations)
        copy.radio.recent = keep(radio.recent)
        copy.smartLists = smartLists.filter { list in
            guard ([list.name] + list.rules.map(\.text)).contains(where: AddressPrivacy.isPrivate(text:)) else { return true }
            omitted.insert("smart:\(list.id)")
            return false
        }
        return (copy, omitted.count)
    }

    private static func withoutPrivateArtwork(_ track: Track) -> Track {
        guard let artwork = track.artwork, artwork.isWebAddress, AddressPrivacy.isPrivate(artwork) else { return track }
        var track = track
        track.artwork = nil
        return track
    }
}

private extension PodcastFeed {
    /// Listening state stays. Addresses that are left out come back with the next refresh.
    func withoutPrivateAddresses(isPersonal: Bool) -> PodcastFeed {
        func clean(_ url: URL?) -> URL? { url.flatMap { isPersonal || AddressPrivacy.isPrivate($0) ? nil : $0 } }
        func clean(_ text: String) -> String { isPersonal || AddressPrivacy.isPrivate(text: text) ? "" : text }

        var copy = self
        copy.siteURL = clean(siteURL)
        copy.artwork = clean(artwork)
        copy.summary = clean(summary)
        copy.lastError = ""
        copy.extra = extra.compactMapValues(\.withoutPrivateText)
        // The next refresh then reads the whole feed.
        copy.etag = nil
        copy.lastModified = nil
        copy.episodes = episodes.compactMap { episode in
            guard !AddressPrivacy.isPrivate(text: episode.id), !AddressPrivacy.isPrivate(text: episode.guid),
                  !AddressPrivacy.isPrivate(text: episode.title) else { return nil }
            var episode = episode
            episode.mediaURL = clean(episode.mediaURL)
            episode.pageURL = clean(episode.pageURL)
            episode.artwork = clean(episode.artwork)
            episode.summary = clean(episode.summary)
            episode.extra = isPersonal ? [:] : episode.extra.compactMapValues(\.withoutPrivateText)
            return episode
        }
        return copy
    }
}

private extension PodcastJSONValue {
    var withoutPrivateText: PodcastJSONValue? {
        switch self {
        case .string(let text): AddressPrivacy.isPrivate(text: text) ? nil : self
        case .array(let values): .array(values.compactMap(\.withoutPrivateText))
        case .object(let values): .object(values.compactMapValues(\.withoutPrivateText))
        default: self
        }
    }
}
