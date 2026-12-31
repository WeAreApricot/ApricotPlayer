import Foundation

enum PodcastFeedParser {
    static func parse(_ data: Data, sourceURL: URL, feedID: String) throws -> PodcastFeedDocument {
        let root = try PodcastXMLReader.read(data)
        let isAtom = root.name == "feed"
        let channel = root.children("channel").first ?? root
        guard isAtom || root.name == "rss" || root.name == "rdf" || channel !== root else {
            throw PodcastError.notAFeed
        }
        // RSS 1.0 keeps items beside the channel.
        var items = isAtom ? root.children("entry") : channel.children("item")
        if items.isEmpty, !isAtom { items = root.children("item") }

        var document = PodcastFeedDocument()
        document.title = PodcastHTML.plainText(channel.childText("title")).replacing("\n", with: " ")
        document.author = author(of: channel)
        document.summary = PodcastHTML.plainText(channel.childText("description", "subtitle", "summary"))
        document.siteURL = isAtom ? atomLink(channel, base: sourceURL, relations: ["alternate", ""])
            : PodcastURL.remote(channel.childText("link"), relativeTo: sourceURL)
        document.artwork = image(of: channel, base: sourceURL)

        let guids = Dictionary(items.map { ($0.childText("guid", "id"), 1) }, uniquingKeysWith: +)
        let dates = PodcastDateParser()
        var used: Set<String> = []
        document.episodes = items.compactMap { item in
            let guid = item.childText("guid", "id")
            guard let episode = episode(item, isAtom: isAtom, base: sourceURL, feedID: feedID, guid: guid,
                                        guidIsUnique: guids[guid] == 1, dates: dates),
                  used.insert(episode.id).inserted else { return nil }
            return episode
        }
        return document
    }

    static func seconds(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespacesAndNewlines).replacing(",", with: ".")
            .split(separator: ":", omittingEmptySubsequences: false)
        guard (1...3).contains(parts.count) else { return nil }
        var total = 0.0
        for part in parts {
            guard let value = Double(part), value.isFinite, value >= 0 else { return nil }
            total = total * 60 + value
        }
        return total > 0 ? total : nil
    }

    private static func episode(_ item: PodcastXMLNode, isAtom: Bool, base: URL, feedID: String, guid: String,
                                guidIsUnique: Bool, dates: PodcastDateParser) -> PodcastEpisode? {
        let media = mediaURL(of: item, isAtom: isAtom, base: base)
        let page = isAtom ? atomLink(item, base: base, relations: ["alternate", ""])
            : PodcastURL.remote(item.childText("link"), relativeTo: base)
        var title = PodcastHTML.plainText(item.childText("title")).replacing("\n", with: " ")
        if title.isEmpty { title = (media ?? page)?.lastPathComponent ?? "" }
        guard !title.isEmpty else { return nil }

        // Prefer the richest description; publishers often shorten one of these fields.
        let descriptions = ["encoded", "description", "summary", "content"].map { item.childText($0) }
        let description = descriptions.max { $0.count < $1.count } ?? ""
        let identity = guidIsUnique ? guid : ""
        return PodcastEpisode(
            id: PodcastEpisode.makeID(feedID: feedID, guid: identity, url: media ?? page, title: title),
            guid: guid,
            title: title,
            summary: PodcastHTML.plainText(description),
            mediaURL: media,
            pageURL: page,
            published: dates.date(item.childText("pubdate", "published", "updated", "date")),
            duration: seconds(item.childText("duration")),
            artwork: image(of: item, base: base),
            extra: PodcastChapters.extra(of: item, base: base)
        )
    }

    private static func mediaURL(of item: PodcastXMLNode, isAtom: Bool, base: URL) -> URL? {
        let groups = item.children("group").flatMap { $0.children("content") }
        let enclosures = item.children("enclosure")
        let atom = item.children("link").filter { $0.attributes["rel"]?.lowercased() == "enclosure" }
        // `media:content` also describes pictures, so it needs an explicit media type.
        let tagged = (item.children("content") + groups).filter(isPlayable)
        let candidates = enclosures + atom + tagged
        let ordered = candidates.filter(isPlayable) + candidates.filter { !isPlayable($0) && !isImage($0) }
        return ordered.lazy.compactMap {
            PodcastURL.remote($0.attributes["url"] ?? $0.attributes["href"], relativeTo: base)
        }.first
    }

    private static func isPlayable(_ node: PodcastXMLNode) -> Bool {
        let kind = (node.attributes["type"] ?? node.attributes["medium"] ?? "").lowercased()
        return kind.hasPrefix("audio") || kind.hasPrefix("video")
    }

    private static func isImage(_ node: PodcastXMLNode) -> Bool {
        (node.attributes["type"] ?? node.attributes["medium"] ?? "").lowercased().hasPrefix("image")
    }

    private static func atomLink(_ node: PodcastXMLNode, base: URL, relations: Set<String>) -> URL? {
        node.children("link").lazy
            .filter { relations.contains($0.attributes["rel"]?.lowercased() ?? "") }
            .compactMap { PodcastURL.remote($0.attributes["href"], relativeTo: base) }.first
    }

    private static func author(of channel: PodcastXMLNode) -> String {
        let names = channel.children("author").map { author in
            let name = author.childText("name")
            return name.isEmpty ? author.text : name
        }
        return names.first { !$0.isEmpty } ?? channel.childText("creator")
    }

    private static func image(of node: PodcastXMLNode, base: URL) -> URL? {
        let images = node.children("image") + node.children("thumbnail")
        let addresses = images.compactMap { $0.attributes["href"] ?? $0.attributes["url"] }
            + images.map { $0.childText("url") } + [node.childText("logo", "icon")]
        return addresses.lazy.compactMap { PodcastURL.remote($0, relativeTo: base) }.first
    }
}
