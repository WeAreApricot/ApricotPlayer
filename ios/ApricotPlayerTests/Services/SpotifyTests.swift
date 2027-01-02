import Foundation
import Testing
@testable import ApricotPlayer

@MainActor struct SpotifyTests {
    private let service = FakeService()
    private let track = SpotifyItem(kind: .track, key: "7a3LWj5xSFhFRYmztS8wgK", title: "T")
    private static let trackBody = """
    {"type":"track","id":"7a3LWj5xSFhFRYmztS8wgK","name":"T","artists":[{"name":"A"},{"name":"B"}],"duration_ms":200000,
    "album":{"name":"Al","images":[{"url":"https://i.scdn.co/640","width":640},{"url":"https://i.scdn.co/300","width":300},{"url":"https://i.scdn.co/64","width":64}]}}
    """

    private func api() -> SpotifyAPI {
        service.answer("api/token", #"{"access_token":"a1","expires_in":3600}"#)
        return SpotifyAPI(account: service.account())
    }

    @Test func entriesAreUnwrapped() async throws {
        let api = api()
        service.answer("me/tracks", """
        {"items":[{"added_at":"x","track":\(Self.trackBody)},null,{"added_at":"x","track":null},
        {"added_at":"x","track":{"type":"track","id":null,"name":"Lokalna"}}],"next":"https://api.spotify.com/v1/me/tracks?offset=50&limit=50"}
        """)
        let page = try await api.page(.library(.track), after: nil)
        #expect(page.items.map(\.uri) == ["spotify:track:7a3LWj5xSFhFRYmztS8wgK"])
        #expect(page.items.first?.author == "A, B")
        #expect(page.items.first?.seconds == 200)
        #expect(page.items.first?.artwork?.lastPathComponent == "300")
        service.answer("offset=50", #"{"items":[],"next":null}"#)
        #expect(try await api.page(.library(.track), after: page.next).next == nil)
    }

    @Test func theTokenNeverGoesToAnotherServer() async throws {
        let api = api()
        await #expect(throws: ServiceError.unreadable) { try await api.page(.recent, after: "https://example.com/v1/me") }
        #expect(service.requests.isEmpty)
    }

    @Test func playlistItemsUseTheNewNameOfTheField() async throws {
        let api = api()
        let playlist = SpotifyItem(kind: .playlist, key: "3cEYpjA9oz9GiPac4AsH4n", title: "P")
        service.answer("playlists/3cEYpjA9oz9GiPac4AsH4n/items", #"{"items":[{"added_at":"x","item":\#(Self.trackBody)}]}"#)
        #expect(try await api.page(.inside(playlist), after: nil).items.count == 1)
        service.answer("playlists/", #"{"error":{"status":404,"message":"Not found"}}"#, status: 404)
        await #expect(throws: ServiceError.spotifyHiddenList) { try await api.page(.inside(playlist), after: nil) }
    }

    @Test func oneSearchShowsEveryKind() async throws {
        let api = api()
        service.answer("v1/search", """
        {"tracks":{"items":[\(Self.trackBody)],"next":"https://api.spotify.com/v1/search?offset=5"},
        "playlists":{"items":[null,{"type":"playlist","id":"3cEYpjA9oz9GiPac4AsH4n","name":"P","owner":{"id":"me","display_name":"Jaz"},"items":{"total":7}}],"next":null}}
        """)
        let page = try await api.page(.search("t", nil), after: nil)
        #expect(page.items.map(\.kind) == [.track, .playlist])
        #expect(page.items.last?.count == 7)
        #expect(page.next == nil)
    }

    @Test(arguments: [
        (403, #"{"error":{"message":"Premium required","reason":"PREMIUM_REQUIRED"}}"#, ServiceError.spotifyPremium),
        (404, #"{"error":{"message":"No active device found","reason":"NO_ACTIVE_DEVICE"}}"#, .spotifyDevice),
        (403, "User not registered in the Developer Dashboard", .spotifyRefused),
        (429, #"{"error":{"message":"x","reason":"QUOTA_EXCEEDED"}}"#, .quota),
        (429, "", .busy), (403, "{}", .notAllowed), (502, "", .offline),
    ])
    func failuresAreExplained(status: Int, body: String, error: ServiceError) async {
        let api = api()
        service.answer("me/player/pause", body, status: status)
        await #expect(throws: error) { try await api.pause() }
    }

    @Test func aRowPlaysInsideItsList() {
        var second = track
        second.key = "1301WleyT98MSxVHPZCA6M"
        let album = SpotifyItem(kind: .album, key: "5ht7ItJgpBH7W6vJ5BqpPr", title: "A")
        #expect(SpotifyRequest([track, second], at: 1, in: .inside(album)) == .context(album.uri, from: second.uri))
        #expect(SpotifyRequest([track, album, second], at: 0, in: .library(.track)) == .items([track.uri, second.uri]))
        #expect(SpotifyRequest([track, second], at: 0, in: .search("t", nil)) == .items([track.uri]))
        #expect(SpotifyRequest([album], at: 0, in: .library(.album)) == nil)
    }

    @Test func playingStartsOnTheOnlyOpenSpotify() async throws {
        let player = SpotifyPlayer(api: api())
        service.answer("me/player/play", #"{"error":{"reason":"NO_ACTIVE_DEVICE"}}"#, status: 404)
        service.answer("me/player/devices", #"{"devices":[{"id":"d1","name":"iPhone","type":"Smartphone","is_active":false}]}"#)
        service.answer("me/player/play?device_id=d1", status: 204)
        service.answer("me/player?", #"{"device":{"name":"iPhone"},"is_playing":true,"progress_ms":5000,"item":\#(Self.trackBody)}"#)
        await player.play(.items([track.uri]))
        #expect(player.problem == nil)
        #expect(player.playback?.isPlaying == true)
        #expect(player.playback?.position == 5)
        let last = service.requests.last { $0.url?.query()?.contains("device_id=d1") == true }
        #expect(service.text(of: last) == #"{"uris":["spotify:track:7a3LWj5xSFhFRYmztS8wgK"]}"#)
    }

    @Test func withoutADeviceTheChoiceWaits() async {
        let player = SpotifyPlayer(api: api())
        service.answer("me/player/play", status: 404)
        service.answer("me/player/devices", """
        {"devices":[{"id":"d1","name":"Mac","type":"Computer","is_active":false},{"id":"d2","name":"Zvočnik","type":"Speaker"},{"id":null,"name":"Skrita"}]}
        """)
        await player.play(.items([track.uri]))
        #expect(player.problem == .spotifyChoice)
        #expect(player.devices.map(\.id) == ["d1", "d2"])
        // A failure on the way does not lose the choice.
        service.answer("device_id=d2", status: 503)
        await player.use(player.devices[1])
        #expect(player.problem == .offline)
        service.answer("device_id=d2", status: 204)
        // It asks a few times, because Spotify needs a moment to start.
        for _ in 0..<3 { service.answer("me/player?", status: 204) }
        await player.use(player.devices[1])
        #expect(player.problem == nil)
        let started = service.text(of: service.requests.last { $0.url?.query()?.contains("device_id") == true })
        #expect(started.contains(track.uri))
    }

    @Test func commandsGoOneAfterAnotherAndEndWithTheSignIn() async {
        let api = api()
        let player = SpotifyPlayer(api: api)
        var pause: Task<Void, Never>?
        service.answer("me/player/play", status: 204)
        service.before.withLock {
            $0 = ("me/player/play", {
                // Asked for while the first one is still on its way, and forgotten before its turn.
                pause = Task { await player.send(.pause) }
                for _ in 0..<20 { await Task.yield() }
                try? api.account.signOut()
            })
        }
        await player.play(.items([track.uri]))
        await pause?.value
        #expect(pause != nil)
        #expect(!service.requests.contains { $0.url?.path().hasSuffix("pause") == true })
        #expect(player.problem == nil)
    }

    @Test func aCommandAfterNextStillWaitsForTheNewItem() async {
        let player = SpotifyPlayer(api: api())
        service.answer("me/player/play", status: 204)
        service.answer("me/player?", #"{"is_playing":true,"progress_ms":150000,"item":\#(Self.trackBody)}"#)
        await player.play(.items([track.uri]))
        service.answer("me/player/next", status: 204)
        service.answer("me/player/pause", status: 403)
        service.answer("me/player?", #"{"is_playing":true,"progress_ms":0,"item":{"type":"track","id":"1301WleyT98MSxVHPZCA6M","name":"U","duration_ms":9000}}"#)
        async let next: Void = player.send(.next)
        async let pause: Void = player.send(.pause)
        while service.requests.last?.url?.path().hasSuffix("pause") != true { await Task.yield() }
        try? await Task.sleep(for: .milliseconds(50))
        await player.send(.seek(180))
        #expect(!service.requests.contains { $0.url?.path().hasSuffix("seek") == true })
        _ = await (next, pause)
        #expect(player.playback?.title == "U")
        #expect(!player.isChanging)
    }

    /// Spotify can cancel the permission itself, and then another account signs in.
    @Test func whatWaitsIsNotForTheNextAccount() async {
        let secrets = MemorySecretStore()
        let api = SpotifyAPI(account: service.account(secrets: secrets))
        service.answer("api/token", #"{"access_token":"a1","expires_in":3600}"#)
        let player = SpotifyPlayer(api: api)
        service.answer("me/player/play", status: 404)
        service.answer("me/player/devices", #"{"devices":[]}"#)
        await player.play(.items([track.uri]))
        #expect(player.problem == .spotifyDevice)
        service.answer("me/player/pause", status: 401)
        service.answer("api/token", #"{"error":"invalid_grant"}"#, status: 400)
        await player.send(.pause)
        #expect(!api.account.isSignedIn)
        #expect(player.problem == nil)
        try? secrets.write(Data("other".utf8), for: FakeService.provider.secret)
        service.answer("api/token", #"{"access_token":"b1","expires_in":3600}"#)
        service.answer("me/player?", status: 204)
        let following = Task { await player.follow() }
        try? await Task.sleep(for: .milliseconds(100))
        following.cancel()
        #expect(service.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer b1")
        #expect(service.requests.count { $0.url?.path().hasSuffix("me/player/play") == true } == 1)
    }

    @Test func aJumpStaysInsideAndAPauseIsRespected() async {
        let player = SpotifyPlayer(api: api())
        service.answer("me/player/play", status: 204)
        service.answer("me/player?", #"{"is_playing":true,"progress_ms":5000,"item":\#(Self.trackBody)}"#)
        await player.play(.items([track.uri]))
        service.answer("me/player/seek", status: 204)
        service.answer("me/player?", status: 429, headers: ["Retry-After": "600"])
        await player.send(.seek(-25))
        #expect(service.requests.contains { $0.url?.query()?.contains("position_ms=0") == true })
        #expect(player.problem == .busy)
        #expect(player.playback?.position == 0)
        let count = service.requests.count
        let following = Task { await player.follow() }
        try? await Task.sleep(for: .milliseconds(100))
        following.cancel()
        #expect(service.requests.count == count)
    }
}
