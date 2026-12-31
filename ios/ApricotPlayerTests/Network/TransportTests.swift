import Foundation
import Testing
@testable import ApricotPlayer

struct TransportTests {
    private let memory = TransportMemory(file: nil)
    private var opener: StreamOpener {
        StreamOpener(memory: memory, probe: StreamProbe(protocols: { [TransportURLProtocol.self] }))
    }

    private func url(_ text: String) throws -> URL { try #require(URL(string: text)) }

    private func load(_ address: String, _ rule: TransportRule) async throws -> Data {
        let request = BroadcastHTTP.request(try url(address), headers: ["Authorization": "Bearer FAKE"])
        return try await CappedLoader(limit: 10_000, rule: rule, protocols: [TransportURLProtocol.self]).load(request)
    }

    // MARK: Rule

    @Test func eachKindOfSourceHasItsRule() throws {
        let plain = try url("http://a.test/live"), secure = try url("https://a.test/live")
        for rule in [TransportRule.fixed, .open, .login(allowsHTTP: false)] { #expect(rule.permits(secure)) }
        #expect(!TransportRule.fixed.permits(plain))
        #expect(TransportRule.open.permits(plain))
        #expect(!TransportRule.login(allowsHTTP: false).permits(plain))
        #expect(TransportRule.login(allowsHTTP: true).permits(plain))
        // Consent for HTTP is not a permission for a server to leave HTTPS.
        #expect(!TransportRule.login(allowsHTTP: true).permitsRedirect(from: secure, to: plain))
        #expect(TransportRule.login(allowsHTTP: true).permitsRedirect(from: plain, to: plain))
        #expect(TransportRule.open.permitsRedirect(from: secure, to: plain))
        #expect(!TransportRule.open.permitsRedirect(from: try url("https://a.test/live?token=X"), to: plain))
    }

    @Test(arguments: [
        ("http://a.test/live/USER/PASS/1.ts", true), ("http://a.test:8080/USER/PASS/1", true), ("http://a.test/USER/PASS/1.m3u8", true),
        ("http://u:p@a.test/live", true), ("http://a.test/live?token=X", true), ("http://a.test/play?id=5", false),
        ("http://a.test/shows/2026/5.mp3", false), ("http://a.test/2026/05/12.mp4", false), ("http://a.test:8000/stream", false),
    ])
    func loginsInAddressesAreRecognised(address: String, isLogin: Bool) throws {
        #expect(try url(address).holdsCredentials == isLogin)
    }

    // MARK: Loading

    @Test func aRedirectNeverTakesALoginToHTTP() async throws {
        for allowsHTTP in [false, true] {
            await #expect(throws: HTTPFailure.insecureRedirect) {
                try await load("https://downgrade-catalog.test/list", .login(allowsHTTP: allowsHTTP))
            }
        }
        await #expect(throws: HTTPFailure.insecureRedirect) { try await load("https://downgrade-catalog.test/list", .fixed) }
        #expect(TransportURLProtocol.requests(to: "catalog.test").isEmpty)
        #expect(try await load("https://move-moved.test/list", .fixed).starts(with: Data("ID3".utf8)))
    }

    @Test func aRequestAgainstTheRuleIsNotSent() async throws {
        for rule in [TransportRule.fixed, .login(allowsHTTP: false)] {
            await #expect(throws: HTTPFailure.insecure) { try await load("http://unsent.test/list", rule) }
        }
        #expect(TransportURLProtocol.requests(to: "unsent.test").isEmpty)
    }

    // MARK: HTTPS first

    @Test func publicMediaTriesHTTPSOnceForEachServer() async throws {
        let request = StreamRequest(url: try url("http://plain-radio.test:8000/live"))
        #expect(try opener.ready(request) == nil)
        let opened = try await opener.prepare(request)
        #expect(opened.url == request.url)
        // Remembered only after it really plays.
        #expect(memory.connection(to: request.url) == nil)
        opener.plays(opened)
        #expect(try opener.ready(request)?.url == request.url)
        #expect(TransportURLProtocol.requests(to: "plain-radio.test") == ["https://plain-radio.test:8000/live"])

        let better = StreamRequest(url: try url("http://both-radio.test/live"))
        let secure = try await opener.prepare(better)
        #expect(secure.url.absoluteString == "https://both-radio.test/live")
        opener.plays(secure)
        #expect(try opener.ready(StreamRequest(url: url("http://both-radio.test/other")))?.url.scheme == "https")
        #expect(TransportURLProtocol.requests(to: "both-radio.test").count == 1)
    }

    @Test func aWebPageOverHTTPSIsNotTheStation() async throws {
        let request = StreamRequest(url: try url("http://page.test/index.html"))
        #expect(try await opener.prepare(request).url.scheme == "http")
    }

    @Test func connectionsSurviveARestartWithoutAddresses() throws {
        let file = URL.temporaryDirectory.appending(path: "connections-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: file) }
        TransportMemory(file: file).remember(.plain, for: try url("http://plain.test/show?token=FAKE_SECRET"))
        let next = TransportMemory(file: file)
        #expect(next.preferred(try url("http://plain.test/a")).scheme == "http")
        #expect(next.preferred(try url("http://new.test/a")).scheme == "https")
        #expect(try Data(contentsOf: file).range(of: Data("FAKE_SECRET".utf8)) == nil)
    }

    // MARK: Streams

    @Test func aStreamWithALoginIsCheckedBeforeThePlayerGetsIt() async throws {
        let login = TransportRule.login(allowsHTTP: true)
        await #expect(throws: StreamError.insecureRedirect) {
            try await opener.prepare(StreamRequest(url: url("https://downgrade-stream.test/live/U/P/1.m3u8"), rule: login, isChannel: true))
        }
        await #expect(throws: StreamError.insecureRedirect) {
            try await opener.prepare(StreamRequest(url: url("https://mixed.test/live/U/P/1.m3u8"), rule: login, isChannel: true))
        }
        // Only the second quality has parts over HTTP.
        await #expect(throws: StreamError.insecureRedirect) {
            try await opener.prepare(StreamRequest(url: url("https://qualities.test/live/U/P/1.m3u8"), rule: login, isChannel: true))
        }
        #expect(TransportURLProtocol.requests(to: "stream.test").isEmpty)
        let portal = StreamRequest(url: try url("https://move-final.test/live/U/P/1.m3u8"), rule: login, cookie: "mac=FAKE", isChannel: true)
        let opened = try await opener.prepare(portal)
        #expect(opened.url.absoluteString == "https://final.test/live/U/P/1.m3u8")
        #expect(opened.cookie == nil)
        await #expect(throws: StreamError.insecure) {
            try await opener.prepare(StreamRequest(url: url("http://tv.test/live/U/P/1.m3u8"), rule: .login(allowsHTTP: false), isChannel: true))
        }
        #expect(TransportURLProtocol.requests(to: "tv.test").isEmpty)
    }

    @Test(arguments: [
        ("http://a.test:80/live/U/P/1.ts", "http://a.test:80/live/U/P/1.m3u8"), ("http://a.test/U/P/1", "http://a.test/live/U/P/1.m3u8"),
        ("http://a.test/news/live.ts?x=1", "http://a.test/news/live.m3u8?x=1"), ("http://a.test/news/mpegts", "http://a.test/news/index.m3u8"),
        ("http://a.test/movie/U/P/1.mkv", nil), ("http://a.test/live/U/P/1.m3u8", nil), ("http://a.test/news/index.m3u8", nil),
    ] as [(String, String?)])
    func knownProvidersOfferHLS(address: String, variant: String?) throws {
        #expect(HLSVariant.candidates(for: try url(address)).first?.absoluteString == variant)
    }

    @Test func transportStreamsPlayAsHLSOrAreExplained() async throws {
        let rule = TransportRule.login(allowsHTTP: true)
        let request = StreamRequest(url: try url("http://hls.test/live/U/P/1.ts"), rule: rule, isChannel: true)
        let opener = opener
        #expect(try await opener.prepare(request).url.pathExtension == "m3u8")
        #expect(try opener.ready(request)?.url.pathExtension == "m3u8")
        await #expect(throws: StreamError.unsupported("MPEG-TS")) {
            try await opener.prepare(StreamRequest(url: url("http://nohls.test/live/U/P/1.ts"), rule: rule, isChannel: true))
        }
        await #expect(throws: StreamError.unsupported("RTMP")) {
            try await opener.prepare(StreamRequest(url: url("rtmp://a.test/live"), isChannel: true))
        }
    }

    @Test func aStationPlaylistLeadsToItsStream() async throws {
        let opened = try await opener.prepare(StreamRequest(url: url("http://plain-list.test/a.pls")))
        #expect(opened.url.absoluteString == "http://plain-list.test/live")
    }

    @Test func aFailedStreamGetsAnotherAddressOrAReason() async throws {
        let listed = try url("http://both.test/live")
        let secure = StreamRequest(url: try url("https://both.test/live"), listed: listed)
        #expect(try await opener.recover(secure)?.url == listed)
        await #expect(throws: StreamError.webPage) { try await opener.recover(StreamRequest(url: url("https://a.test/x.html"))) }
        await #expect(throws: StreamError.unsupported("MPEG-TS")) { try await opener.recover(StreamRequest(url: url("https://a.test/x.ts"))) }
        #expect(try await opener.recover(StreamRequest(url: url("https://a.test/x.mp3"))) == nil)
    }

    @Test func aLinkWithALoginIsNotOpenedOverHTTP() {
        #expect(MediaImport.direct("http://a.test/talk.mp3", name: "") != nil)
        #expect(MediaImport.direct("http://a.test/talk.mp3?token=X", name: "") == nil)
        #expect(MediaImport.direct("https://a.test/talk.mp3?token=X", name: "") != nil)
    }
}
