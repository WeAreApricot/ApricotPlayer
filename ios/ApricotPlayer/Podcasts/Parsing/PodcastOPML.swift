import Foundation

enum PodcastOPML {
    static let maximumBytes = 5_000_000

    /// Reads nested outlines. The category comes from its attribute or the enclosing folder.
    static func parse(_ data: Data) throws -> [PodcastFeed] {
        guard data.count <= maximumBytes else { throw PodcastError.tooLarge }
        let root = try PodcastXMLReader.read(data)
        guard root.name == "opml" else { throw PodcastError.unreadableFile }
        var feeds: [PodcastFeed] = []
        var known: Set<String> = []
        for body in root.children("body") { collect(body, folder: "", into: &feeds, known: &known) }
        guard !feeds.isEmpty else { throw PodcastError.noFeedsInFile }
        return feeds
    }

    static func write(_ feeds: [PodcastFeed]) -> Data {
        let outlines = feeds.map { feed in
            var line = "    <outline type=\"rss\" text=\"\(escape(feed.title))\" title=\"\(escape(feed.title))\""
            line += " xmlUrl=\"\(escape(feed.url.absoluteString))\""
            if let site = feed.siteURL { line += " htmlUrl=\"\(escape(site.absoluteString))\"" }
            if !feed.category.isEmpty { line += " category=\"\(escape(feed.category))\"" }
            return line + "/>"
        }
        return Data("""
        <?xml version="1.0" encoding="UTF-8"?>
        <opml version="2.0">
          <head><title>ApricotPlayer</title></head>
          <body>
        \(outlines.joined(separator: "\n"))
          </body>
        </opml>

        """.utf8)
    }

    private static func collect(_ node: PodcastXMLNode, folder: String, into feeds: inout [PodcastFeed], known: inout Set<String>) {
        for outline in node.children("outline") {
            let title = outline.attributes["title"].flatMap { $0.isEmpty ? nil : $0 } ?? outline.attributes["text"] ?? ""
            if let url = PodcastURL.remote(outline.attributes["xmlurl"]) {
                let category = outline.attributes["category"].flatMap { $0.isEmpty ? nil : $0 } ?? folder
                let feed = PodcastFeed(url: url, title: title, category: category)
                if known.insert(feed.id).inserted { feeds.append(feed) }
            }
            let isFolder = outline.attributes["xmlurl"] == nil
            collect(outline, folder: isFolder && !title.isEmpty ? title : folder, into: &feeds, known: &known)
        }
    }

    private static func escape(_ text: String) -> String {
        // XML 1.0 forbids most control characters even when escaped.
        String(String.UnicodeScalarView(text.unicodeScalars.filter { $0.value >= 0x20 }))
            .replacing("&", with: "&amp;").replacing("<", with: "&lt;").replacing(">", with: "&gt;")
            .replacing("\"", with: "&quot;")
    }
}
