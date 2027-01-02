import Foundation

/// The parts of the answers of YouTube Data API v3 that the app uses.
struct YouTubeAnswer: Decodable {
    var nextPageToken: String?
    var items: [Entry]?

    struct Entry: Decodable {
        var id: Identity?
        var snippet: Snippet?
        var contentDetails: Details?
        var rating: String?
    }

    /// Text in most answers, an object in search results.
    struct Identity: Decodable {
        var video: String?
        var channel: String?
        var playlist: String?
        var plain: String?

        private enum CodingKeys: String, CodingKey {
            case video = "videoId", channel = "channelId", playlist = "playlistId"
        }

        init(from decoder: any Decoder) throws {
            if let text = try? decoder.singleValueContainer().decode(String.self) {
                plain = text
            } else {
                let values = try decoder.container(keyedBy: CodingKeys.self)
                video = try values.decodeIfPresent(String.self, forKey: .video)
                channel = try values.decodeIfPresent(String.self, forKey: .channel)
                playlist = try values.decodeIfPresent(String.self, forKey: .playlist)
            }
        }
    }

    struct Snippet: Decodable {
        var title: String?
        var channelTitle: String?
        var channelId: String?
        var publishedAt: String?
        var liveBroadcastContent: String?
        var thumbnails: [String: Thumbnail]?
        var resourceId: Identity?
        /// Missing for private and deleted videos on a playlist.
        var videoOwnerChannelTitle: String?
        var videoOwnerChannelId: String?
    }

    struct Thumbnail: Decodable {
        var url: String?
    }

    struct Details: Decodable {
        var duration: String?
        var itemCount: Int?
        var videoId: String?
        var videoPublishedAt: String?
        var relatedPlaylists: Related?
    }

    struct Related: Decodable {
        var uploads: String?
    }

    struct Failure: Decodable {
        struct Body: Decodable { var errors: [Reason]? }
        struct Reason: Decodable { var reason: String? }
        var error: Body?
    }
}

extension YouTubeItem {
    init?(_ entry: YouTubeAnswer.Entry, as kind: Kind) {
        guard let snippet = entry.snippet, let title = snippet.title else { return nil }
        let key: String? = switch kind {
        case .video: entry.contentDetails?.videoId ?? entry.id?.video ?? entry.id?.plain
        case .channel: snippet.resourceId?.channel ?? entry.id?.channel ?? entry.id?.plain
        case .playlist: entry.id?.playlist ?? entry.id?.plain
        }
        // Keys become a part of addresses and of the player's page.
        guard let key, key.wholeMatch(of: /[A-Za-z0-9_-]{2,100}/) != nil else { return nil }
        self.init(kind: kind, key: key, title: title)
        channel = snippet.videoOwnerChannelTitle ?? snippet.channelTitle ?? ""
        channelID = snippet.videoOwnerChannelId ?? snippet.channelId ?? ""
        isLive = snippet.liveBroadcastContent == "live"
        count = entry.contentDetails?.itemCount
        seconds = entry.contentDetails?.duration.flatMap(Self.seconds)
        if kind == .video {
            published = (entry.contentDetails?.videoPublishedAt ?? snippet.publishedAt).flatMap { try? Date($0, strategy: .iso8601) }
        }
        let picture = snippet.thumbnails?["medium"] ?? snippet.thumbnails?["default"]
        artwork = picture?.url.flatMap(URL.init(string:))
    }

    /// Reads a duration such as PT1H2M3S. A live stream has P0D.
    static func seconds(_ text: String) -> Double? {
        guard let match = text.wholeMatch(of: /P(?:(\d+)D)?(?:T(?:(\d+)H)?(?:(\d+)M)?(?:(\d+)S)?)?/) else { return nil }
        func number(_ part: Substring?) -> Double { part.flatMap { Double($0) } ?? 0 }
        return number(match.1) * 86_400 + number(match.2) * 3_600 + number(match.3) * 60 + number(match.4)
    }

    /// Search results carry titles escaped for a web page.
    static func unescaped(_ text: String) -> String {
        guard text.contains("&") else { return text }
        return text.replacing("&#39;", with: "'").replacing("&quot;", with: "\"")
            .replacing("&lt;", with: "<").replacing("&gt;", with: ">").replacing("&amp;", with: "&")
    }
}
