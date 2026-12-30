import Foundation

/// Decides what may leave the phone in a backup. Private items are left out when a backup is made,
/// and the ones on the phone are kept when it is restored.
struct BackupPrivacy: Sendable {
    /// Podcasts with a login. Addresses of their episodes are often personal.
    let loginFeeds: Set<String>

    init(_ podcasts: PodcastLibrary) {
        loginFeeds = Set(podcasts.feeds.filter { $0.hasLogin == true }.map(\.id))
    }

    func isPrivate(_ track: Track) -> Bool {
        if track.kind == .iptv || AddressPrivacy.isPrivate(text: track.title) || AddressPrivacy.isPrivate(text: track.subtitle) { return true }
        if track.kind == .radio, !track.id.hasPrefix("radio:" + Station.customPrefix) { return false }
        if track.url.isWebAddress, AddressPrivacy.isPrivate(track.url) { return true }
        if track.kind == .episode, let feed = PodcastEpisode.feedID(of: track.id), loginFeeds.contains(feed) { return true }
        return isPrivate(id: track.id)
    }

    /// The identifier of a link is its address; the one of an episode holds the address of its podcast.
    func isPrivate(id: String) -> Bool {
        if AddressPrivacy.isPrivate(text: id) { return true }
        guard let feed = PodcastEpisode.feedID(of: id) else { return false }
        return isPrivate(feedID: feed)
    }

    func isPrivate(_ feed: PodcastFeed) -> Bool { AddressPrivacy.isPrivate(feed.url) || isPrivate(feedID: feed.id) }

    func isPrivate(_ station: Station) -> Bool {
        guard station.isCustom else { return false }
        return station.hasPrivateAddress || [station.url, station.urlResolved].contains(where: AddressPrivacy.isPrivate(text:))
    }

    /// Keys of podcasts have no scheme.
    private func isPrivate(feedID: String) -> Bool {
        AddressPrivacy.isPrivate(text: feedID.contains("://") ? feedID : "https://" + feedID)
    }
}
