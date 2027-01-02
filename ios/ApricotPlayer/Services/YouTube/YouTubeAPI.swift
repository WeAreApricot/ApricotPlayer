import Foundation

/// YouTube Data API v3. Without a sign-in it uses the key of the app, which works only with this bundle ID.
@MainActor
struct YouTubeAPI {
    typealias Page = PagedList<YouTubeItem>.Page

    static let shared = YouTubeAPI(
        key: Bundle.main.object(forInfoDictionaryKey: "APRICOT_YOUTUBE_API_KEY") as? String, account: .youtube
    )

    let key: String
    let account: ServiceAccount?
    var http = ServiceHTTP.live

    init?(key: String?, account: ServiceAccount?, http: ServiceHTTP = .live) {
        guard let key = key?.trimmed, !key.isEmpty else { return nil }
        self.key = key
        self.account = account
        self.http = http
    }

    func page(_ source: YouTubeSource, after token: String?) async throws -> Page {
        switch source {
        case .search(let query, let kind): return try await search(query, kind, token)
        case .popular:
            return try await list("videos", [
                "part": "snippet,contentDetails", "chart": "mostPopular", "maxResults": "50",
                "regionCode": Locale.current.region?.identifier ?? "US",
            ], token, as: .video)
        case .subscriptions:
            return try await list("subscriptions", ["part": "snippet", "mine": "true", "order": "alphabetical", "maxResults": "50"], token, as: .channel)
        case .playlists:
            return try await list("playlists", ["part": "snippet,contentDetails", "mine": "true", "maxResults": "50"], token, as: .playlist)
        case .channelPlaylists(let channel):
            return try await list("playlists", ["part": "snippet,contentDetails", "channelId": channel.key, "maxResults": "50"], token, as: .playlist)
        case .liked:
            return try await list("videos", ["part": "snippet,contentDetails", "myRating": "like", "maxResults": "50"], token, as: .video)
        case .playlist(let playlist): return try await videos(on: playlist.key, token)
        case .channel(let channel):
            let answer = try await get("channels", ["part": "contentDetails", "id": channel.key])
            guard let uploads = answer.items?.first?.contentDetails?.relatedPlaylists?.uploads else { throw ServiceError.notFound }
            return try await videos(on: uploads, token)
        }
    }

    func video(_ key: String) async throws -> YouTubeItem? {
        try await list("videos", ["part": "snippet,contentDetails", "id": key], nil, as: .video).items.first
    }

    func playlist(_ key: String) async throws -> YouTubeItem? {
        try await list("playlists", ["part": "snippet,contentDetails", "id": key], nil, as: .playlist).items.first
    }

    func isLiked(_ video: YouTubeItem) async throws -> Bool {
        try await get("videos/getRating", ["id": video.key]).items?.first?.rating == "like"
    }

    func like(_ video: YouTubeItem, _ isLiked: Bool) async throws {
        _ = try await send(request("videos/rate", ["id": video.key, "rating": isLiked ? "like" : "none"], method: "POST"))
    }

    func add(_ video: YouTubeItem, to playlist: YouTubeItem) async throws {
        struct Body: Encodable {
            struct Snippet: Encodable {
                var playlistId: String
                var resourceId: Resource
            }
            struct Resource: Encodable {
                var kind = "youtube#video"
                var videoId: String
            }
            var snippet: Snippet
        }
        var request = request("playlistItems", ["part": "snippet"], method: "POST")
        request.httpBody = try JSONEncoder().encode(Body(snippet: .init(playlistId: playlist.key, resourceId: .init(videoId: video.key))))
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        _ = try await send(request)
    }

    private func search(_ query: String, _ kind: YouTubeItem.Kind?, _ token: String?) async throws -> Page {
        let answer = try await get("search", [
            "part": "snippet", "q": query, "maxResults": "50",
            "type": kind?.rawValue ?? YouTubeItem.Kind.allCases.map(\.rawValue).joined(separator: ","),
        ], token)
        let items = (answer.items ?? []).compactMap { entry -> YouTubeItem? in
            let kind: YouTubeItem.Kind = entry.id?.video != nil ? .video : entry.id?.channel != nil ? .channel : .playlist
            guard var item = YouTubeItem(entry, as: kind) else { return nil }
            item.title = YouTubeItem.unescaped(item.title)
            item.channel = YouTubeItem.unescaped(item.channel)
            return item
        }
        return Page(items: await withDetails(items), next: answer.nextPageToken)
    }

    private func videos(on playlist: String, _ token: String?) async throws -> Page {
        let answer = try await get("playlistItems", ["part": "snippet,contentDetails", "playlistId": playlist, "maxResults": "50"], token)
        // Private and deleted videos have no owner and cannot be played.
        let items = (answer.items ?? []).filter { $0.snippet?.videoOwnerChannelTitle != nil }.compactMap { YouTubeItem($0, as: .video) }
        return Page(items: await withDetails(items), next: answer.nextPageToken)
    }

    /// Search results come without durations, and playlists also do not tell what is live. A list is useful without this too.
    private func withDetails(_ items: [YouTubeItem]) async -> [YouTubeItem] {
        let keys = items.filter { $0.kind == .video }.map(\.key)
        var details: [String: YouTubeItem] = [:]
        // A search can give a few more than 50 videos, and one question takes at most 50.
        for start in stride(from: 0, to: keys.count, by: 50) {
            let part = keys[start..<min(start + 50, keys.count)].joined(separator: ",")
            for entry in (try? await get("videos", ["part": "snippet,contentDetails", "id": part]))?.items ?? [] {
                if let video = YouTubeItem(entry, as: .video) { details[video.key] = video }
            }
        }
        return items.map { item in
            var item = item
            guard item.kind == .video, let found = details[item.key] else { return item }
            item.seconds = found.seconds
            item.isLive = found.isLive
            return item
        }
    }

    private func list(_ path: String, _ values: [String: String], _ token: String?, as kind: YouTubeItem.Kind) async throws -> Page {
        let answer = try await get(path, values, token)
        return Page(items: (answer.items ?? []).compactMap { YouTubeItem($0, as: kind) }, next: answer.nextPageToken)
    }

    private func get(_ path: String, _ values: [String: String], _ token: String? = nil) async throws -> YouTubeAnswer {
        var values = values
        values["pageToken"] = token
        let data = try await send(request(path, values))
        guard let answer = try? JSONDecoder().decode(YouTubeAnswer.self, from: data) else { throw ServiceError.unreadable }
        return answer
    }

    private func request(_ path: String, _ values: [String: String], method: String = "GET") -> URLRequest {
        let url = URL(string: "https://www.googleapis.com/youtube/v3/")!.appending(path: path)
            .appending(queryItems: values.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0, value: $1) })
        return DriveHTTP.request(url, method: method)
    }

    private func send(_ request: URLRequest) async throws -> Data {
        var request = request
        let (data, response): (Data, HTTPURLResponse)
        if let account, account.isSignedIn {
            (data, response) = try await account.send(request)
        } else {
            request.setValue(key, forHTTPHeaderField: "X-Goog-Api-Key")
            request.setValue(Bundle.main.bundleIdentifier, forHTTPHeaderField: "X-Ios-Bundle-Identifier")
            (data, response) = try await http.send(request)
        }
        guard !(200..<300).contains(response.statusCode) else { return data }
        let reasons = (try? JSONDecoder().decode(YouTubeAnswer.Failure.self, from: data))?.error?.errors?.compactMap(\.reason) ?? []
        if reasons.contains(where: ["quotaExceeded", "dailyLimitExceeded"].contains) { throw ServiceError.quota }
        if response.statusCode == 429 || reasons.contains(where: ["rateLimitExceeded", "userRateLimitExceeded"].contains) { throw ServiceError.busy }
        if reasons.contains("youtubeSignupRequired") { throw ServiceError.youtubeChannel }
        throw switch response.statusCode {
        case 401: ServiceError.signIn
        case 404: ServiceError.notFound
        case 500...: ServiceError.offline
        default: ServiceError.notAllowed
        }
    }
}
