import Foundation

/// Spotify Web API. It lists the catalog and the library and controls the Spotify app; the sound never comes here.
@MainActor
struct SpotifyAPI {
    typealias Page = PagedList<SpotifyItem>.Page

    static let shared = ServiceAccount.spotify.map(SpotifyAPI.init)

    let account: ServiceAccount

    // MARK: Lists

    func page(_ source: SpotifySource, after next: String?) async throws -> Page {
        switch source {
        case .search(let query, let kind): return try await search(query, kind, next)
        case .library(.artist):
            let answer = try await get(next, or: "me/following", ["type": "artist", "limit": "50"])
            return Page(items: answer.artists?.objects ?? [], next: answer.artists?.next)
        case .library(let kind): return try await list(next, "me/\(kind.rawValue)s", ["limit": "50"])
        case .recent: return try await list(next, "me/player/recently-played", ["limit": "50"])
        case .top: return try await list(next, "me/top/tracks", ["limit": "50"])
        case .queue:
            let answer = try await get(nil, or: "me/player/queue")
            return Page(items: SpotifyAnswer.List(items: answer.queue).objects, next: nil)
        case .inside(let item): return try await inside(item, next)
        }
    }

    private func search(_ query: String, _ kind: SpotifyItem.Kind?, _ next: String?) async throws -> Page {
        // Everything together has no common next page, so a kind has to be chosen for more.
        let kinds = kind.map { [$0] } ?? SpotifyItem.Kind.allCases
        let answer = try await get(next, or: "search", [
            "q": query, "type": kinds.map(\.rawValue).joined(separator: ","), "limit": kind == nil ? "5" : "10",
        ])
        return Page(items: answer.lists.flatMap(\.objects), next: kind == nil ? nil : answer.lists.first?.next)
    }

    private func inside(_ item: SpotifyItem, _ next: String?) async throws -> Page {
        switch item.kind {
        case .album:
            var page = try await list(next, "albums/\(item.key)/tracks", ["limit": "50"])
            // Tracks inside an album come without its cover.
            page.items = page.items.map { track in
                var track = track
                track.artwork = track.artwork ?? item.artwork
                return track
            }
            return page
        case .artist: return try await list(next, "artists/\(item.key)/albums", ["include_groups": "album,single", "limit": "10"])
        case .show: return try await list(next, "shows/\(item.key)/episodes", ["limit": "50"])
        case .playlist:
            do {
                return try await list(next, "playlists/\(item.key)/items", ["limit": "50", "additional_types": "track,episode"])
            } catch ServiceError.notAllowed, ServiceError.notFound {
                throw ServiceError.spotifyHiddenList
            }
        case .track, .episode: return Page(items: [item], next: nil)
        }
    }

    private func list(_ next: String?, _ path: String, _ values: [String: String]) async throws -> Page {
        let answer = try await get(next, or: path, values)
        return Page(items: SpotifyAnswer.List(items: answer.items).objects, next: answer.next)
    }

    // MARK: Library

    func userID() async throws -> String {
        struct User: Decodable { var id: String }
        return try decode(User.self, from: try await send(request("me")))?.id ?? ""
    }

    func isSaved(_ item: SpotifyItem) async throws -> Bool {
        try decode([Bool].self, from: try await send(request("me/library/contains", ["uris": item.uri])))?.first ?? false
    }

    func save(_ item: SpotifyItem, _ isSaved: Bool) async throws {
        _ = try await send(request("me/library", ["uris": item.uri], method: isSaved ? "PUT" : "DELETE"))
    }

    func add(_ item: SpotifyItem, to playlist: SpotifyItem) async throws {
        _ = try await send(request("playlists/\(playlist.key)/items", method: "POST", body: ["uris": .texts([item.uri])]))
    }

    // MARK: Playback

    /// `nil` when nothing plays on any device.
    func state() async throws -> SpotifyPlayback? {
        let data = try await send(request("me/player", ["additional_types": "track,episode"]))
        return try decode(SpotifyAnswer.State.self, from: data).map(SpotifyPlayback.init)
    }

    func devices() async throws -> [SpotifyDevice] {
        try await get(nil, or: "me/player/devices").devices?.compactMap(SpotifyDevice.init) ?? []
    }

    func play(_ wanted: SpotifyRequest?, on device: String?) async throws {
        var body: [String: Value]?
        switch wanted {
        case .context(let uri, let first):
            body = ["context_uri": .text(uri)]
            if let first { body?["offset"] = .object(["uri": first]) }
        case .items(let uris): body = ["uris": .texts(uris)]
        case nil: body = nil
        }
        _ = try await send(request("me/player/play", device.map { ["device_id": $0] } ?? [:], method: "PUT", body: body))
    }

    func move(to device: String) async throws {
        _ = try await send(request("me/player", method: "PUT", body: ["device_ids": .texts([device]), "play": .flag(true)]))
    }

    func pause() async throws { try await command("pause", method: "PUT") }
    func next() async throws { try await command("next", method: "POST") }
    func previous() async throws { try await command("previous", method: "POST") }
    func seek(to seconds: Double) async throws { try await command("seek", ["position_ms": String(Int(seconds * 1000))], method: "PUT") }
    func shuffle(_ isOn: Bool) async throws { try await command("shuffle", ["state": isOn ? "true" : "false"], method: "PUT") }
    func repeats(_ mode: SpotifyPlayback.Repeat) async throws { try await command("repeat", ["state": mode.rawValue], method: "PUT") }
    func queue(_ item: SpotifyItem) async throws { try await command("queue", ["uri": item.uri], method: "POST") }

    private func command(_ name: String, _ values: [String: String] = [:], method: String) async throws {
        _ = try await send(request("me/player/\(name)", values, method: method))
    }

    // MARK: Requests

    private enum Value: Encodable {
        case text(String), texts([String]), flag(Bool), object([String: String])

        func encode(to encoder: any Encoder) throws {
            var container = encoder.singleValueContainer()
            switch self {
            case .text(let value): try container.encode(value)
            case .texts(let value): try container.encode(value)
            case .flag(let value): try container.encode(value)
            case .object(let value): try container.encode(value)
            }
        }
    }

    private func get(_ next: String?, or path: String, _ values: [String: String] = [:]) async throws -> SpotifyAnswer {
        var request = request(path, values)
        if let next {
            // The sign-in goes only to Spotify.
            guard let url = URL(string: next), url.scheme == "https", url.host() == "api.spotify.com" else { throw ServiceError.unreadable }
            request.url = url
        }
        guard let answer = try decode(SpotifyAnswer.self, from: try await send(request)) else { throw ServiceError.unreadable }
        return answer
    }

    /// An empty answer means that there is nothing to tell.
    private func decode<Value: Decodable>(_ type: Value.Type, from data: Data) throws -> Value? {
        guard !data.isEmpty else { return nil }
        let decoder = JSONDecoder()
        decoder.keyDecodingStrategy = .convertFromSnakeCase
        do { return try decoder.decode(type, from: data) } catch { throw ServiceError.unreadable }
    }

    private func request(
        _ path: String, _ values: [String: String] = [:], method: String = "GET", body: [String: Value]? = nil
    ) -> URLRequest {
        let url = URL(string: "https://api.spotify.com/v1/")!.appending(path: path)
            .appending(queryItems: values.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0, value: $1) })
        let data = body.flatMap { try? JSONEncoder().encode($0) }
        return DriveHTTP.request(url, method: method, body: data, type: data == nil ? nil : "application/json")
    }

    private func send(_ request: URLRequest) async throws -> Data {
        let (data, response) = try await account.send(request)
        guard !(200..<300).contains(response.statusCode) else { return data }
        let failure = (try? JSONDecoder().decode(SpotifyAnswer.Failure.self, from: data))?.error
        // For an account that is not among the testers, this is sometimes plain text.
        let message = failure?.message ?? String(decoding: data.prefix(500), as: UTF8.self)
        throw switch (response.statusCode, failure?.reason) {
        case (_, "PREMIUM_REQUIRED"): ServiceError.spotifyPremium
        case (_, "NO_ACTIVE_DEVICE"): ServiceError.spotifyDevice
        case (429, "QUOTA_EXCEEDED"): ServiceError.quota
        case (429, _): ServiceError.busy
        case (403, _) where message.localizedCaseInsensitiveContains("registered"): ServiceError.spotifyRefused
        case (401, _): ServiceError.signIn
        case (404, _) where request.url?.path().hasPrefix("/v1/me/player") == true: ServiceError.spotifyDevice
        case (404, _): ServiceError.notFound
        case (500..., _): ServiceError.offline
        default: ServiceError.notAllowed
        }
    }
}
