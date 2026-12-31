import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
struct IPTVStoreTests {
    private let folder: TemporaryFolder
    private let secrets = MemorySecretStore()

    init() throws {
        folder = try TemporaryFolder()
    }

    private func store(_ server: FakeServer) -> IPTVStore {
        IPTVStore(directory: folder.url, secrets: secrets, client: IPTVClient(http: server.http))
    }

    private func draft(_ kind: IPTVSourceKind, address: String) -> IPTVDraft {
        var draft = IPTVDraft(name: "Dom", kind: kind)
        draft.secret.address = address
        draft.secret.username = "USER"
        draft.secret.password = "SE/CR+ET"
        draft.secret.mac = "00-1a-79-00-00-01"
        return draft
    }

    @Test func aPlaylistChannelOpensAfterRestartWithoutLeakingItsAddress() async throws {
        let address = "https://tv.test/get.php?username=USER&password=FAKE_SECRET"
        let server = FakeServer { _ in "#EXTM3U\n#EXTINF:-1 group-title=\"Novice\",Ena\nhttps://tv.test/live/USER/FAKE_SECRET/1.m3u8\n" }
        let first = store(server)
        try first.save(draft(.playlist, address: address), replacing: nil)
        let source = try #require(first.sources.first)
        let session = first.session(for: source)
        await session.open()
        #expect(session.phase == .loaded)
        let track = try #require(session.channels.first).track(in: source)
        #expect(track.url.scheme == "apricot-iptv")
        #expect(track.subtitle == "Novice")

        for saved in [try JSONEncoder().encode(track), try folder.contents()] {
            #expect(saved.range(of: Data("FAKE_SECRET".utf8)) == nil)
            #expect(saved.range(of: Data("tv.test".utf8)) == nil)
        }
        let restarted = store(FakeServer { _ in throw HTTPFailure.connection })
        #expect(try restarted.stream(for: track.url).url.absoluteString == "https://tv.test/live/USER/FAKE_SECRET/1.m3u8")

        try restarted.remove(source)
        #expect(throws: IPTVError.sourceGone) { try restarted.stream(for: track.url) }
        #expect(try secrets.read("iptv.\(source.id)") == nil)
    }

    @Test func aFailedRefreshKeepsChannelsAndGuide() async throws {
        let isDown = Flag()
        let start = Date.now.addingTimeInterval(-600)
        let hours = [start, start.addingTimeInterval(3600)].map {
            $0.formatted(Date.VerbatimFormatStyle(format: "\(year: .defaultDigits)\(month: .twoDigits)\(day: .twoDigits)\(hour: .twoDigits(clock: .twentyFourHour, hourCycle: .zeroBased))\(minute: .twoDigits)00", timeZone: .gmt, calendar: Calendar(identifier: .gregorian)))
        }
        let server = FakeServer { request in
            if isDown.value { throw HTTPFailure.status(503) }
            return request.url?.path() == "/guide.xml"
                ? "<tv><programme channel=\"one\" start=\"\(hours[0])\" stop=\"\(hours[1])\"><title>Oddaja</title></programme></tv>"
                : "#EXTM3U\n#EXTINF:-1 tvg-id=\"one\",Ena\nhttps://tv.test/1.m3u8\n"
        }
        let store = store(server)
        var draft = draft(.playlist, address: "https://tv.test/list.m3u")
        draft.secret.guideAddress = "https://tv.test/guide.xml"
        try store.save(draft, replacing: nil)
        let source = try #require(store.sources.first)
        let session = store.session(for: source)
        await session.open()
        #expect(session.guide.nowNext("one", at: .now).now?.title == "Oddaja")
        let revision = session.revision
        isDown.value = true
        await session.refresh()
        #expect(session.phase == .failed(IPTVError.http(503).localizedDescription))
        #expect(session.channels.map(\.name) == ["Ena"])
        #expect(session.guide.nowNext("one", at: .now).now?.title == "Oddaja")
        #expect(session.revision == revision)
    }

    @Test func xtreamItemsOfDifferentKindsStayApart() async throws {
        let server = FakeServer { request in
            switch request.value(of: "action") {
            case "get_live_categories": "[{\"category_id\":\"1\",\"category_name\":\"Novice\"}]"
            case "get_live_streams": "[{\"stream_id\":5,\"name\":\"Pet\",\"category_id\":1,\"num\":3}]"
            case "get_vod_streams": "[{\"stream_id\":\"5\",\"name\":\"Film\",\"container_extension\":\"mkv\"}]"
            case "get_series": "[{\"series_id\":5,\"name\":\"Serija\"}]"
            case "get_series_info": "{\"episodes\":{\"10\":[{\"id\":\"8\",\"title\":\"B\",\"episode_num\":1}],\"2\":[{\"id\":7,\"title\":\"A\",\"episode_num\":1,\"container_extension\":\"mp4\"}]}}"
            default: "[]"
            }
        }
        let store = store(server)
        try store.save(draft(.xtream, address: "https://tv.test/player_api.php"), replacing: nil)
        let source = try #require(store.sources.first)
        let channels = try await IPTVClient(http: server.http).channels(.xtream, store.draft(of: source).secret)
        #expect(channels.map(\.kind) == [.live, .movie, .series])
        #expect(channels[0].group == "Novice")
        #expect(server.sent[0].value(of: "password") == "SE/CR+ET")
        #expect(server.sent[0].url?.absoluteString.contains("CR%2BET") == true)
        let tracks = channels.map { $0.track(in: source) }
        #expect(Set(tracks.map(\.id)).count == 3)
        #expect(tracks.prefix(2).map { BroadcastReference.isOnDemand($0.url) } == [false, true])
        #expect(try store.stream(for: tracks[0].url).url.absoluteString == "https://tv.test/live/USER/SE%2FCR+ET/5.m3u8")
        #expect(try store.stream(for: tracks[1].url).url.absoluteString == "https://tv.test/movie/USER/SE%2FCR+ET/5.mkv")
        let episodes = try await store.session(for: source).episodes(of: channels[2])
        #expect(episodes.map(\.group) == ["2", "10"])
        #expect(try store.stream(for: episodes[0].track(in: source).url).url.path().hasPrefix("/series/USER/"))
    }

    @Test func aLoginIsNotSentOverHTTPWithoutConsent() async throws {
        let server = FakeServer { _ in "[]" }
        let store = store(server)
        var draft = draft(.xtream, address: "http://tv.test")
        #expect(throws: StreamError.insecure) { try store.save(draft, replacing: nil) }
        #expect(store.sources.isEmpty)
        await #expect(throws: StreamError.insecure) { try await IPTVClient(http: server.http).channels(.xtream, draft.secret) }
        #expect(server.sent.isEmpty)
        draft.secret.answerHTTP(true)
        try store.save(draft, replacing: nil)
        let source = try #require(store.sources.first)
        #expect(try store.draft(of: source).secret.allowsHTTP)
        await #expect(throws: IPTVError.noChannels) { try await IPTVClient(http: server.http).channels(.xtream, draft.secret) }
        #expect(!server.sent.isEmpty)
        // The answer belongs to one server.
        draft.secret.address = "http://other.test"
        #expect(throws: StreamError.insecure) { try draft.checked() }
    }

    @Test func aListWithHTTPLoginsAsksOnce() async throws {
        let server = FakeServer { _ in "#EXTM3U\n#EXTINF:-1,Ena\nhttp://tv.test/USER/FAKE_SECRET/1\n" }
        let store = store(server)
        try store.save(draft(.playlist, address: "https://tv.test/list.m3u"), replacing: nil)
        let source = try #require(store.sources.first)
        let session = store.session(for: source)
        await session.open()
        let reference = try #require(session.channels.first).track(in: source).url
        #expect(session.needsHTTPAnswer)
        #expect(throws: StreamError.insecure) { try store.stream(for: reference) }
        try store.answerHTTP(false, for: source.id)
        await session.refresh()
        #expect(!session.needsHTTPAnswer)
        try store.answerHTTP(true, for: source.id)
        #expect(try store.stream(for: reference).rule == .login(allowsHTTP: true))
        // The answer changes nothing about the content.
        try store.save(store.draft(of: source), replacing: source)
        #expect(try store.stream(for: reference).url.path() == "/USER/FAKE_SECRET/1")
    }

    @Test func aLoginOfAnOlderVersionStillLoads() throws {
        let old = #"{"address":"https://tv.test","username":"USER","password":"P","mac":"","guideAddress":"","usesProviderGuide":true,"prefersHLS":false}"#
        let secret = try JSONDecoder().decode(IPTVSecret.self, from: Data(old.utf8))
        #expect(secret.username == "USER")
        #expect(!secret.isHTTPAnswered)
    }

    @Test func recentChannelsKeepOnlyReferences() throws {
        let recent = RecentChannels(directory: folder.url)
        let source = IPTVSource(name: "Dom", kind: .playlist)
        let first = IPTVChannel(id: "a", name: "Ena", link: "http://tv.test/USER/FAKE_SECRET/1").track(in: source)
        let second = IPTVChannel(id: "b", name: "Dva", link: "http://tv.test/USER/FAKE_SECRET/2").track(in: source)
        let station = Track(title: "Radio", url: BroadcastReference.station("my-1").url, kind: .iptv)
        for track in [first, second, first, station] { recent.played(track, keepsHistory: true) }
        #expect(RecentChannels(directory: folder.url).tracks == [first, second])
        #expect(try folder.contents().range(of: Data("FAKE_SECRET".utf8)) == nil)
        recent.removeAll(of: source.id)
        #expect(recent.tracks.isEmpty)
    }

    @Test func aRefusedXtreamLoginIsExplained() async throws {
        let server = FakeServer { _ in "{\"user_info\":{\"auth\":0}}" }
        let secret = draft(.xtream, address: "https://tv.test").secret
        await #expect(throws: IPTVError.loginRefused) { try await IPTVClient(http: server.http).channels(.xtream, secret) }
    }

    @Test func aPortalMakesALinkJustBeforePlaying() async throws {
        let server = FakeServer { request in
            switch request.value(of: "action") {
            case "handshake": "{\"js\":{\"token\":\"TOKEN\"}}"
            case "get_genres": "{\"js\":[{\"id\":\"1\",\"title\":\"Novice\"}]}"
            case "get_all_channels": "{\"js\":{\"data\":[{\"id\":\"9\",\"name\":\"Ena\",\"tv_genre_id\":\"1\",\"cmd\":\"ffrt http://localhost/ch/9_\"}]}}"
            case "create_link": "{\"js\":{\"cmd\":\"ffmpeg http://cdn.test/9.m3u8?play_token=X\"}}"
            default: "{\"js\":{}}"
            }
        }
        let store = store(server)
        try store.save(draft(.stalker, address: "https://portal.test/c/"), replacing: nil)
        let source = try #require(store.sources.first)
        let session = store.session(for: source)
        await session.open()
        let channel = try #require(session.channels.first)
        #expect(channel.group == "Novice")
        #expect(channel.needsPreparation(in: source))
        let reference = channel.track(in: source).url
        #expect(throws: IPTVError.noPlaybackLink) { try store.stream(for: reference) }
        // The portal is secure, but its link is not: the listener decides first.
        await #expect(throws: StreamError.insecure) { try await store.prepare(reference) }
        try store.answerHTTP(true, for: source.id)
        let link = try await store.prepare(reference)
        #expect(link.url.absoluteString == "http://cdn.test/9.m3u8?play_token=X")
        // The identity of the portal does not go to another server.
        #expect(link.cookie == nil)
        #expect(try store.stream(for: reference) == link)
        let last = try #require(server.sent.last)
        #expect(last.url?.path() == "/server/load.php")
        #expect(last.value(of: "cmd") == "ffrt http://localhost/ch/9_")
        #expect(last.value(forHTTPHeaderField: "Authorization") == "Bearer TOKEN")
        #expect(last.value(forHTTPHeaderField: "Cookie")?.contains("mac=00%3A1A%3A79%3A00%3A00%3A01") == true)
    }

    @Test func aChangedLoginForgetsOldContentButANewNameDoesNot() async throws {
        let server = FakeServer { _ in "#EXTM3U\n#EXTINF:-1,Ena\nhttps://tv.test/1.m3u8\n" }
        let store = store(server)
        try store.save(draft(.playlist, address: "https://tv.test/a.m3u"), replacing: nil)
        let source = try #require(store.sources.first)
        await store.session(for: source).open()
        let reference = try #require(store.session(for: source).channels.first).track(in: source).url
        var changed = try store.draft(of: source)
        changed.name = "Drugo ime"
        try store.save(changed, replacing: source)
        #expect(try store.stream(for: reference).url.absoluteString == "https://tv.test/1.m3u8")
        changed.secret.address = "https://tv.test/b.m3u"
        try store.save(changed, replacing: store.sources.first)
        #expect(throws: IPTVError.channelGone) { try store.stream(for: reference) }
    }

    @Test func aDamagedSourceListIsKeptAside() throws {
        try Data("{".utf8).write(to: folder.url.appending(path: "iptv.json"))
        let store = store(FakeServer { _ in "" })
        #expect(store.message != nil)
        let names = try FileManager.default.contentsOfDirectory(atPath: folder.url.path(percentEncoded: false))
        #expect(names.contains { $0.hasPrefix("iptv.json.unreadable") })
    }

    @Test func incompleteForms() {
        #expect(throws: IPTVError.incomplete) { try IPTVDraft(name: " ").checked() }
        #expect(throws: IPTVError.needsWebAddress) { try draft(.playlist, address: "tv.test").checked() }
        #expect(throws: StreamError.insecure) { try draft(.xtream, address: "http://portal.test").checked() }
        var portal = draft(.stalker, address: "https://portal.test")
        portal.secret.mac = "00:1A:79"
        #expect(throws: IPTVError.invalidMAC) { try portal.checked() }
    }

    @Test func categoriesKeepTheProvidersOrder() async throws {
        let channels = [("a", "Šport"), ("b", ""), ("c", "Šport"), ("d", "Novice")].map { IPTVChannel(id: $0.0, name: $0.0, group: $0.1) }
        let groups = await ChannelGroup.categories(of: .live, in: channels)
        #expect(groups.map(\.count) == [4, 2, 1, 1])
        #expect(groups.map(\.filter.group) == [nil, "Šport", "", "Novice"])
        #expect(await groups[1].filter.apply(to: channels).map(\.id) == ["a", "c"])
    }
}
