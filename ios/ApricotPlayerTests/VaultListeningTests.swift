import Foundation
import Testing
@testable import ApricotPlayer

/// The whole way from a title to sound, with a real player and an invented server.
@MainActor
struct VaultListeningTests {
    let transport = VaultFakeTransport()
    let folder: VaultTestFolder
    let fixture: PlaybackFixture
    let model: VaultModel

    init() throws {
        folder = try VaultTestFolder()
        fixture = try PlaybackFixture()
        let defaults = try #require(UserDefaults(suiteName: folder.url.appending(path: "defaults").path))
        transport.acceptLogin()
        model = VaultModel(
            client: VaultClient(transport: transport), store: VaultFakeStore(VaultSample.credentials), files: folder.files,
            resumes: VaultResumeStore(), cache: VaultCache(root: folder.url.appending(path: "cache")), defaults: defaults, announce: { _ in }
        )
        fixture.player.vault = model
    }

    private func tone(_ seconds: Double) throws -> Data {
        try Data(contentsOf: fixture.recording("tone-\(seconds)", seconds: seconds).url)
    }

    /// Silence as MP3 with 128 kbit/s, the usual format at AudioVault.
    private func silentMP3(minutes: Int) -> Data {
        let frame = Data([0xff, 0xfb, 0x90, 0xc4]) + Data(count: 413)
        var data = Data()
        data.reserveCapacity(frame.count * minutes * 2298)
        for _ in 0..<(minutes * 2297) { data += frame }
        return data
    }

    @Test(.timeLimit(.minutes(1)))
    func startsLongFilmAtOnce() async throws {
        defer { fixture.close() }
        // An hour of sound that needs far longer than the test to arrive.
        transport.reply("GET", "/download/101", .init(type: "audio/mpeg", body: silentMP3(minutes: 60), pause: .milliseconds(20)))
        let player = fixture.player
        player.play(movie)
        try await fixture.wait("sound", timeout: .seconds(6)) { player.phase == .ready && player.elapsed > 0.3 }
        #expect(abs((player.duration ?? 0) - 3600) < 1)
        player.jump(to: 1800, remembersOrigin: false)
        try await fixture.wait("position after a jump") { player.elapsed > 1800.3 }
        // The jump needs one more, and nothing else does.
        #expect(transport.requests(to: "/download/101") == 2)
        #expect(model.recentDownloads == 2)
    }

    private var movie: Track { VaultPart(number: "101").track(name: "A Film", title: VaultSample.movie) }

    @Test(.timeLimit(.minutes(1)))
    func playsAgainWithoutRequest() async throws {
        defer { fixture.close() }
        transport.reply("GET", "/download/101", .init(type: "audio/wav", body: try tone(3)))
        let player = fixture.player
        let part = VaultPart(number: "101")
        player.play(movie)
        try await fixture.wait("sound") { player.elapsed > 0.2 && model.cache.recording(part) != nil }
        let count = transport.requests.count
        player.stop()
        player.play(movie)
        try await fixture.wait("sound again") { player.phase == .ready && player.elapsed > 0.2 }
        #expect(transport.requests.count == count)
    }

    @Test(.timeLimit(.minutes(1)))
    func continuesUnfinishedFilmWithoutRequest() async throws {
        defer { fixture.close() }
        transport.reply("GET", "/download/101", .init(type: "audio/mpeg", body: silentMP3(minutes: 60), pause: .milliseconds(5)))
        let player = fixture.player
        player.play(movie, at: 3000)
        try await fixture.wait("sound near the end") { player.elapsed > 3000.3 }
        let count = transport.requests(to: "/download/101")
        try await Task.sleep(for: .seconds(2))
        player.stop()
        player.play(movie, at: 3005)
        try await fixture.wait("sound again") { player.phase == .ready && player.elapsed > 3005.3 }
        // The end may still be missing, but the listener does not wait for it.
        #expect(transport.requests(to: "/download/101") <= count + 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func standaloneEpisodeInShowsPlaysWithoutUnpacking() async throws {
        defer { fixture.close() }
        let show = VaultSample.show
        transport.reply("GET", "/download/7", .init(type: "audio/mpeg", name: "episode.mp3", body: silentMP3(minutes: 2)))
        await model.prepare()
        await model.showEpisodes(of: show)
        #expect(model.episodes[show.id] == .single)
        await model.showEpisodes(of: show)
        #expect(transport.requests(to: "/download/7") == 1)
        fixture.player.play(VaultPart(number: show.id).track(name: show.name, title: show))
        try await fixture.wait("episode") { fixture.player.elapsed > 0.2 }
    }

    @Test func opensEpisodesAfterPasswordIsCorrected() async throws {
        defer { fixture.close() }
        transport.reply("POST", "/login", .init(url: "https://direct.audiovault.net/login"))
        transport.reply("GET", "/download/7", .init(type: "application/zip", body: VaultTestArchive(files: ["1.mp3": "one"]).data()))
        await model.prepare()
        await model.showEpisodes(of: VaultSample.show)
        #expect(model.episodes["7"] == .failed(.loginFailed))
        #expect(model.email == nil)
        transport.acceptLogin()
        try await model.signIn(email: "a@example.com", password: "right", remember: false)
        await model.showEpisodes(of: VaultSample.show)
        guard case .ready = model.episodes["7"] else {
            Issue.record("The old error stays")
            return
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func playsFilmInsidePackage() async throws {
        defer { fixture.close() }
        let package = VaultTestArchive([.init(name: "A Film/film.wav", data: try tone(2))]).data()
        transport.reply("GET", "/download/101", .init(type: "application/zip", body: package))
        fixture.player.play(movie)
        try await fixture.wait("sound") { fixture.player.elapsed > 0.2 }
    }

    @Test(.timeLimit(.minutes(1)))
    func playsEpisodesInOrder() async throws {
        defer { fixture.close() }
        let package = VaultTestArchive([
            .init(name: "S1/02 Second.wav", data: try tone(3)), .init(name: "S1/01 First.wav", data: try tone(1), isDeflated: false),
        ]).data()
        transport.reply("GET", "/download/7", .init(type: "application/zip", body: package))
        await model.prepare()
        await model.loadEpisodes(of: VaultSample.show)
        guard case .ready(let list) = model.episodes["7"] else {
            Issue.record("No list of episodes")
            return
        }
        let tracks = list.tracks(of: VaultSample.show)
        #expect(tracks.map(\.title) == ["01 First", "02 Second"])
        #expect(tracks.map(\.subtitle) == ["A Show, S1", "A Show, S1"])

        let player = fixture.player
        player.playAll(tracks)
        try await fixture.wait("second episode") { player.current?.title == "02 Second" && player.elapsed > 0.2 }
        // One for the list and one for each episode.
        #expect(transport.requests(to: "/download/7") == 3)
    }

    @Test(.timeLimit(.minutes(1)))
    func explainsWhyItDoesNotPlay() async throws {
        defer { fixture.close() }
        transport.reply("GET", "/download/101", .init(status: 404))
        fixture.player.play(movie)
        try await fixture.wait("error") { fixture.player.phase == .failed }
        #expect(fixture.player.errorText == VaultError.notFound.localizedDescription)
    }

    @Test(.timeLimit(.minutes(1)))
    func explainsLostConnection() async throws {
        defer { fixture.close() }
        transport.reply("GET", "/download/101", .init(type: "audio/wav", body: try tone(120), breaksAfter: 100_000), .init(status: 503))
        let player = fixture.player
        player.play(movie)
        try await fixture.wait("error", timeout: .seconds(40)) { player.phase == .failed }
        #expect(player.errorText == VaultError.serverUnavailable.localizedDescription)
    }

    @Test func recognizesRecordings() throws {
        let part = VaultPart(number: "7", member: "S 1/Épisode #1: 50%.mp3")
        let track = part.track(name: "x", title: VaultSample.show)
        #expect(VaultPart(track) == part)
        #expect(SyncAddress.portable(track.url.absoluteString) == nil)
        // The file of a download that was deleted.
        let deleted = Track(title: "x", url: URL(filePath: "/x.mp3"), kind: .audioVault, id: part.trackID)
        #expect(VaultPart(deleted) == part)
        #expect(VaultPart(Track(title: "x", url: track.url, kind: .direct)) == nil)
        #expect(VaultPart(Track(title: "x", url: URL(string: "https://example.com/download/7")!, kind: .audioVault)) == nil)
    }
}
