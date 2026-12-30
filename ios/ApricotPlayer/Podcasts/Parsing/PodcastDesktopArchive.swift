import Foundation

/// Reads and writes the desktop `rss_feeds.json`, keeping fields iPhone does not know.
enum PodcastDesktopArchive {
    static let maximumBytes = 64 * 1024 * 1024
    private static let feedKeys: Set = ["title", "url", "site_url", "category", "last_checked", "created_at", "last_error", "items"]
    private static let episodeKeys: Set = ["title", "url", "webpage_url", "guid", "media_url", "description",
                                           "duration_seconds", "timestamp", "played", "played_at", "play_count", "kind", "channel"]

    static func decode(_ data: Data) throws -> [PodcastFeed] {
        guard data.count <= maximumBytes else { throw PodcastError.tooLarge }
        guard let values = try? JSONDecoder().decode([[String: PodcastJSONValue]].self, from: data) else {
            throw PodcastError.unreadableFile
        }
        let feeds = values.compactMap(feed)
        guard !feeds.isEmpty else { throw PodcastError.noFeedsInFile }
        return feeds
    }

    static func encode(_ feeds: [PodcastFeed]) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(feeds.map(object))
    }

    private static func feed(_ value: [String: PodcastJSONValue]) -> PodcastFeed? {
        guard let url = PodcastURL.remote(value["url"]?.string) else { return nil }
        var feed = PodcastFeed(url: url, title: value["title"]?.string ?? "", category: value["category"]?.string ?? "",
                               createdAt: date(value["created_at"]))
        feed.siteURL = PodcastURL.remote(value["site_url"]?.string)
        feed.lastChecked = date(value["last_checked"])
        feed.lastError = value["last_error"]?.string ?? ""
        feed.extra = value.filter { !feedKeys.contains($0.key) }
        guard case .array(let items) = value["items"] else { return feed }
        let guids = Dictionary(items.map { (text($0, "guid"), 1) }, uniquingKeysWith: +)
        var used: Set<String> = []
        feed.episodes = items.compactMap { item in
            guard case .object(let object) = item,
                  let episode = episode(object, feedID: feed.id, guidIsUnique: guids[text(item, "guid")] == 1),
                  used.insert(episode.id).inserted else { return nil }
            return episode
        }
        return feed
    }

    private static func episode(_ value: [String: PodcastJSONValue], feedID: String, guidIsUnique: Bool) -> PodcastEpisode? {
        let page = PodcastURL.remote(value["webpage_url"]?.string)
        let address = PodcastURL.remote(value["url"]?.string)
        let title = value["title"]?.string ?? ""
        // An empty `media_url` means that the entry is an article without audio.
        let media = value["media_url"] == nil ? address : PodcastURL.remote(value["media_url"]?.string)
        let guid = value["guid"]?.string ?? ""
        guard !title.isEmpty, media != nil || address != nil || page != nil else { return nil }
        let id = PodcastEpisode.makeID(feedID: feedID, guid: guidIsUnique ? guid : "", url: media ?? page ?? address, title: title)
        return PodcastEpisode(
            id: id, guid: guid, title: title, summary: value["description"]?.string ?? "",
            mediaURL: media, pageURL: page ?? (media == nil ? address : nil), published: date(value["timestamp"]),
            duration: value["duration_seconds"]?.number.flatMap { $0 > 0 ? $0 : nil },
            isPlayed: value["played"]?.bool ?? false, playedAt: date(value["played_at"]),
            playCount: Int(exactly: value["play_count"]?.number?.rounded() ?? 0) ?? 0,
            extra: value.filter { !episodeKeys.contains($0.key) }
        )
    }

    private static func object(_ feed: PodcastFeed) -> [String: PodcastJSONValue] {
        var value = feed.extra
        value["title"] = .string(feed.title)
        value["url"] = .string(feed.url.absoluteString)
        value["site_url"] = .string(feed.siteURL?.absoluteString ?? "")
        // Episodes of a private feed often have personal addresses, which must not leave the phone.
        let episodes = feed.hasLogin == true ? [] : feed.episodes
        value["items"] = .array(episodes.compactMap { object($0, channel: feed.title).map(PodcastJSONValue.object) })
        if !feed.category.isEmpty { value["category"] = .string(feed.category) }
        if !feed.lastError.isEmpty { value["last_error"] = .string(feed.lastError) }
        value["last_checked"] = feed.lastChecked.map { .double($0.timeIntervalSince1970) }
        value["created_at"] = feed.createdAt.map { .double($0.timeIntervalSince1970) }
        return value
    }

    private static func object(_ episode: PodcastEpisode, channel: String) -> [String: PodcastJSONValue]? {
        guard let url = episode.mediaURL ?? episode.pageURL else { return nil }
        var value = episode.extra
        value["title"] = .string(episode.title)
        value["url"] = .string(url.absoluteString)
        value["webpage_url"] = .string((episode.pageURL ?? url).absoluteString)
        value["media_url"] = .string(episode.mediaURL?.absoluteString ?? "")
        value["guid"] = .string(episode.guid)
        value["description"] = .string(episode.summary)
        value["kind"] = .string("rss_item")
        value["channel"] = .string(channel)
        value["timestamp"] = .double(episode.published?.timeIntervalSince1970 ?? 0)
        value["duration_seconds"] = episode.duration.map(PodcastJSONValue.double)
        value["played"] = .bool(episode.isPlayed)
        value["played_at"] = episode.playedAt.map { .double($0.timeIntervalSince1970) }
        if episode.playCount > 0 { value["play_count"] = .int(Int64(episode.playCount)) }
        return value
    }

    private static func date(_ value: PodcastJSONValue?) -> Date? {
        value?.number.flatMap { $0 > 0 ? Date(timeIntervalSince1970: $0) : nil }
    }

    private static func text(_ value: PodcastJSONValue, _ key: String) -> String {
        if case .object(let object) = value { object[key]?.string ?? "" } else { "" }
    }
}
