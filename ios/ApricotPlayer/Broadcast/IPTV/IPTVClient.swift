import Foundation

/// Reads playlists, Xtream servers, Stalker portals and programme guides.
struct IPTVClient: Sendable {
    private static let limit = M3UParser.maximumSize

    var http = BroadcastHTTP.live

    @concurrent
    func channels(_ kind: IPTVSourceKind, _ secret: IPTVSecret) async throws -> [IPTVChannel] {
        switch kind {
        case .playlist:
            if let bookmark = secret.playlistBookmark {
                let (data, _) = try Self.file(bookmark, limit: Self.limit, unreadable: .playlistUnreadable, tooLarge: .playlistTooLarge)
                return try M3UParser.parse(data, base: nil)
            }
            guard let url = URL.web(secret.address) else { throw IPTVError.needsWebAddress }
            return try M3UParser.parse(try await data(url, rule: secret.rule(for: url)), base: url)
        case .xtream: return try await xtream(secret)
        case .stalker: return try await StalkerPortal(secret: secret, client: self).channels()
        }
    }

    /// `nil` when the source has no guide.
    @concurrent
    func guide(_ kind: IPTVSourceKind, _ secret: IPTVSecret, for channels: [IPTVChannel]) async throws -> ProgrammeGuide? {
        let wanted = Set(channels.lazy.map(\.guideID).filter { !$0.isEmpty })
        let packed: Data
        if let bookmark = secret.guideBookmark {
            packed = try Self.file(bookmark, limit: XMLTVParser.maximumSize, unreadable: .guideUnreadable, tooLarge: .guideTooLarge).data
        } else if let url = secret.guideURL(kind: kind) {
            do {
                packed = try await http.fetch(BroadcastHTTP.request(url, timeout: 60), XMLTVParser.maximumSize, secret.guideRule(for: url))
            } catch let failure as HTTPFailure {
                throw failure == .tooLarge ? IPTVError.guideTooLarge : IPTVError.reason(failure)
            }
        } else if !secret.guideAddress.trimmed.isEmpty {
            throw IPTVError.needsWebAddress
        } else {
            return nil
        }
        return try XMLTVParser.parse(packed, wanted: wanted)
    }

    /// The episodes of a series, season by season; the group is the season.
    @concurrent
    func episodes(of series: IPTVChannel, _ secret: IPTVSecret) async throws -> [IPTVChannel] {
        guard let address = XtreamAddress(secret) else { throw IPTVError.needsWebAddress }
        let answer = try await json(address.request("get_series_info", [URLQueryItem(name: "series_id", value: series.providerID)]), secret) as? [String: Any]
        let seasons: [(String, [[String: Any]])]
        if let named = answer?["episodes"] as? [String: Any] {
            seasons = named.compactMap { key, value in (value as? [[String: Any]]).map { (key, $0) } }
                .sorted { (Int($0.0) ?? .max, $0.0) < (Int($1.0) ?? .max, $1.0) }
        } else if let listed = answer?["episodes"] as? [[[String: Any]]] {
            seasons = listed.enumerated().map { (String($0.offset + 1), $0.element) }
        } else {
            throw IPTVError.noEpisodes
        }
        let episodes = seasons.flatMap { season, items in
            items.compactMap { item -> IPTVChannel? in
                let id = Self.text(item["id"])
                let type = Self.text(item["container_extension"])
                guard id.isProviderToken else { return nil }
                return IPTVChannel(
                    id: "episode:\(id)", name: Self.text(item["title"]), group: season, number: Self.text(item["episode_num"]),
                    kind: .episode, providerID: id, fileExtension: type.isProviderToken ? type : "mp4")
            }
        }
        guard !episodes.isEmpty else { throw IPTVError.noEpisodes }
        return episodes
    }

    private func xtream(_ secret: IPTVSecret) async throws -> [IPTVChannel] {
        guard let address = XtreamAddress(secret) else { throw IPTVError.needsWebAddress }
        var channels: [IPTVChannel] = []
        for (kind, categories, streams) in [
            (ChannelKind.live, "get_live_categories", "get_live_streams"),
            (.movie, "get_vod_categories", "get_vod_streams"),
            (.series, "get_series_categories", "get_series"),
        ] {
            var groups: [String: String] = [:]
            for item in try await list(address.request(categories), secret) {
                groups[Self.text(item["category_id"])] = Self.text(item["category_name"])
            }
            var seen = Set<String>()
            for item in try await list(address.request(streams), secret) {
                let id = Self.text(item[kind == .series ? "series_id" : "stream_id"])
                guard id.isProviderToken, seen.insert(id).inserted else { continue }
                let type = Self.text(item["container_extension"])
                // A live channel follows the source's setting when it plays.
                let fileExtension = kind == .movie ? (type.isProviderToken ? type : "mp4") : ""
                channels.append(
                    IPTVChannel(
                        // The provider numbers films apart from channels, so
                        // the same number can mean different items.
                        id: kind == .live ? id : "\(kind.rawValue):\(id)", name: IPTVChannel.shown(Self.text(item["name"])),
                        group: groups[Self.text(item["category_id"])] ?? "", number: Self.text(item["num"]),
                        guideID: Self.text(item["epg_channel_id"]), kind: kind, providerID: id, fileExtension: fileExtension))
            }
        }
        guard !channels.isEmpty else { throw IPTVError.noChannels }
        return channels
    }

    private func list(_ url: URL?, _ secret: IPTVSecret) async throws -> [[String: Any]] {
        let value = try await json(url, secret)
        if let items = value as? [Any] { return items.compactMap { $0 as? [String: Any] } }
        if let object = value as? [String: Any] {
            // A refused login answers every question with the account.
            if object["user_info"] != nil { throw IPTVError.loginRefused }
            if object.isEmpty { return [] }
        }
        throw IPTVError.invalidData
    }

    func json(_ url: URL?, _ secret: IPTVSecret, headers: [String: String] = [:]) async throws -> Any {
        guard let url else { throw IPTVError.needsWebAddress }
        let response = try await data(url, headers: headers, rule: secret.rule(for: url))
        guard let value = try? JSONSerialization.jsonObject(with: response, options: .fragmentsAllowed) else {
            throw IPTVError.invalidData
        }
        return value
    }

    private func data(_ url: URL, headers: [String: String] = [:], rule: TransportRule) async throws -> Data {
        do {
            return try await http.fetch(BroadcastHTTP.request(url, headers: headers), Self.limit, rule)
        } catch let failure as HTTPFailure {
            throw IPTVError.reason(failure)
        }
    }

    /// Providers send numbers as numbers or as text.
    static func text(_ value: Any?) -> String {
        switch value {
        case let text as String: text
        case let number as NSNumber: number.stringValue
        default: ""
        }
    }

    private static func file(
        _ bookmark: Data, limit: Int, unreadable: IPTVError, tooLarge: IPTVError
    ) throws -> (data: Data, url: URL) {
        var isStale = false
        guard let url = try? URL(resolvingBookmarkData: bookmark, bookmarkDataIsStale: &isStale) else { throw unreadable }
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        guard let size = try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize else { throw unreadable }
        guard size <= limit else { throw tooLarge }
        // Coordination downloads a file that is only in iCloud Drive.
        var result: Data?
        NSFileCoordinator().coordinate(readingItemAt: url, options: [], error: nil) { result = try? Data(contentsOf: $0) }
        guard let result else { throw unreadable }
        return (result, url)
    }
}
