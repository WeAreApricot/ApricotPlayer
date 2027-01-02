import Foundation
import Testing
@testable import ApricotPlayer

@MainActor struct YouTubeTests {
    private let service = FakeService()
    private let video = YouTubeItem(kind: .video, key: "Abc123-X_YZ", title: "V")

    private func api(account: ServiceAccount? = nil) throws -> YouTubeAPI {
        try #require(YouTubeAPI(key: "key", account: account, http: service.http))
    }

    @Test func searchShowsPlainTitlesAndDurations() async throws {
        service.answer("/search?", """
        {"nextPageToken":"N","items":[
        {"id":{"kind":"youtube#video","videoId":"Abc123-X_YZ"},"snippet":{"title":"Rock &amp; Roll &#39;26","channelTitle":"A &quot;B&quot;","publishedAt":"2026-01-02T03:04:05Z","liveBroadcastContent":"none"}},
        {"id":{"kind":"youtube#channel","channelId":"UC123"},"snippet":{"title":"Kanal","channelId":"UC123"}},
        {"id":{"kind":"youtube#playlist","playlistId":"PL123"},"snippet":{"title":"Seznam"}},
        {"id":{"kind":"youtube#video","videoId":"\\");x(\\""},"snippet":{"title":"Slab ključ"}}]}
        """)
        service.answer("/videos?", #"{"items":[{"id":"Abc123-X_YZ","snippet":{"title":"V"},"contentDetails":{"duration":"PT1H2M3S"}}]}"#)
        let page = try await api().page(.search("rock", nil), after: nil)
        #expect(page.items.map(\.id) == ["video:Abc123-X_YZ", "channel:UC123", "playlist:PL123"])
        #expect(page.items[0].title == "Rock & Roll '26")
        #expect(page.items[0].channel == #"A "B""#)
        #expect(page.items[0].seconds == 3_723)
        #expect(page.next == "N")
        let request = try #require(service.requests.first)
        #expect(request.value(forHTTPHeaderField: "X-Goog-Api-Key") == "key")
        #expect(request.value(forHTTPHeaderField: "X-Ios-Bundle-Identifier") == Bundle.main.bundleIdentifier)
        #expect(request.url?.absoluteString.contains("key=") == false)
    }

    @Test func moreThanFiftyVideosAreAskedInParts() async throws {
        let entries = (10..<62).map { #"{"id":{"videoId":"AAAAAAAAA\#($0)"},"snippet":{"title":"V"}}"# }
        service.answer("/search?", #"{"items":[\#(entries.joined(separator: ","))]}"#)
        service.answer("/videos?", #"{"items":[{"id":"AAAAAAAAA10","snippet":{"title":"V"},"contentDetails":{"duration":"PT1S"}}]}"#)
        service.answer("/videos?", #"{"items":[{"id":"AAAAAAAAA61","snippet":{"title":"V"},"contentDetails":{"duration":"PT2S"}}]}"#)
        let items = try await api().page(.search("v", .video), after: nil).items
        #expect(items.count == 52)
        #expect(items.first?.seconds == 1)
        #expect(items.last?.seconds == 2)
    }

    @Test func aPlaylistLeavesOutVideosThatCannotPlay() async throws {
        service.answer("/playlistItems?", """
        {"items":[{"id":"x1","snippet":{"title":"Private video"},"contentDetails":{"videoId":"AAAAAAAAAAA"}},
        {"id":"x2","snippet":{"title":"Dober","channelTitle":"Lastnik seznama","videoOwnerChannelTitle":"Lastnik videa"},"contentDetails":{"videoId":"BBBBBBBBBBB"}}]}
        """)
        // Without durations the list is still shown.
        let page = try await api().page(.playlist(YouTubeItem(kind: .playlist, key: "PL1", title: "")), after: nil)
        #expect(page.items.map(\.key) == ["BBBBBBBBBBB"])
        #expect(page.items.first?.channel == "Lastnik videa")
        service.answer("/playlistItems?", #"{"items":[{"snippet":{"title":"Prenos","videoOwnerChannelTitle":"K"},"contentDetails":{"videoId":"BBBBBBBBBBB"}}]}"#)
        service.answer("/videos?", #"{"items":[{"id":"BBBBBBBBBBB","snippet":{"title":"Prenos","liveBroadcastContent":"live"},"contentDetails":{"duration":"P0D"}}]}"#)
        let live = try await api().page(.playlist(YouTubeItem(kind: .playlist, key: "PL1", title: "")), after: nil)
        #expect(live.items.first?.isLive == true)
    }

    @Test func aSignInReplacesTheKey() async throws {
        let account = service.account()
        service.answer("api/token", #"{"access_token":"a1","expires_in":3600}"#)
        service.answer("/subscriptions?", #"{"items":[{"id":"s1","snippet":{"title":"K","resourceId":{"channelId":"UC9"}}}]}"#)
        let page = try await api(account: account).page(.subscriptions, after: nil)
        #expect(page.items.map(\.id) == ["channel:UC9"])
        #expect(service.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer a1")
        #expect(service.requests.last?.value(forHTTPHeaderField: "X-Goog-Api-Key") == nil)
    }

    @Test(arguments: [
        (403, "quotaExceeded", ServiceError.quota), (403, "rateLimitExceeded", .busy), (403, "forbidden", .notAllowed),
        (404, "playlistNotFound", .notFound), (500, "backendError", .offline), (401, "youtubeSignupRequired", .youtubeChannel),
    ])
    func failuresAreExplained(status: Int, reason: String, error: ServiceError) async throws {
        service.answer("/videos?", #"{"error":{"errors":[{"reason":"\#(reason)"}]}}"#, status: status)
        await #expect(throws: error) { try await api().page(.popular, after: nil) }
    }

    @Test func durationsAreRead() {
        #expect(YouTubeItem.seconds("PT45S") == 45)
        #expect(YouTubeItem.seconds("P1DT1M") == 86_460)
        #expect(YouTubeItem.seconds("P0D") == 0)
        #expect(YouTubeItem.seconds("?") == nil)
    }

    @Test func thePlayerGoesThroughItsQueue() {
        var second = video
        second.key = "BBBBBBBBBBB"
        let player = YouTubePlayer(items: [video, second])
        var scripts: [String] = []
        player.run = { scripts.append($0) }
        player.handle(.ready)
        player.handle(.state(1))
        #expect(player.isPlaying)
        player.handle(.time(position: 20, duration: 100, rate: 1))
        player.jump(-30)
        #expect(player.position == 0)
        // A report from before the jump does not move it back.
        player.handle(.time(position: 20, duration: 100, rate: 1))
        #expect(player.position == 0)
        player.jump(500)
        #expect(player.position == 100)
        player.handle(.state(0))
        #expect(player.current == second)
        #expect(scripts.last == #"player.loadVideoById("BBBBBBBBBBB")"#)
        // The end of the video before does not skip this one.
        player.handle(.state(0))
        #expect(player.phase == .loading)
        player.handle(.state(1))
        player.handle(.state(0))
        #expect(player.phase == .ended)
        #expect(!player.hasNext)
    }

    @Test func thePageFollowsWhatWasChosen() {
        var second = video
        second.key = "BBBBBBBBBBB"
        let player = YouTubePlayer(items: [video, second])
        var opened: [String] = [], scripts: [String] = []
        player.open = { opened.append($0) }
        player.run = { scripts.append($0) }
        player.begin()
        // Chosen before the page is ready.
        player.next()
        #expect(scripts.isEmpty)
        player.handle(.ready)
        #expect(scripts == [#"player.loadVideoById("BBBBBBBBBBB")"#])
        // A page that does not work is opened again.
        player.handle(.broken)
        player.play()
        #expect(opened == [video.key, second.key])
        #expect(player.phase == .loading)
        // Nothing starts under a sheet.
        scripts = []
        player.isActive = false
        player.handle(.ready)
        player.handle(.state(1))
        #expect(player.phase == .paused)
        player.isActive = true
        // Opened anew, the page has not played the next one yet, so this is an earlier end.
        player.handle(.broken)
        player.play()
        player.handle(.state(0))
        #expect(player.phase == .loading)
        #expect(scripts.allSatisfy { $0 == "player.pauseVideo()" })
    }

    @Test func aPageThatNeverAnswersCanBeOpenedAgain() async {
        let player = YouTubePlayer(items: [video], patience: .milliseconds(20))
        var opened = 0
        player.open = { _ in opened += 1 }
        player.begin()
        for _ in 0..<100 where player.phase == .loading { try? await Task.sleep(for: .milliseconds(20)) }
        #expect(player.phase != .loading)
        player.play()
        #expect(opened == 2)
    }

    @Test func aVideoThatCannotPlayIsNotSkippedInSilence() {
        let player = YouTubePlayer(items: [video, video])
        player.handle(.error(150))
        guard case .failed = player.phase else {
            Issue.record("The failure is not shown")
            return
        }
        #expect(player.index == 0)
    }

    @Test func thePageReportsOnlyKnownEvents() {
        #expect(YouTubePage.event(from: ["event": "state", "value": 1]) == .state(1))
        #expect(YouTubePage.event(from: ["event": "time", "position": 1.5, "duration": 9, "rate": 1]) == .time(position: 1.5, duration: 9, rate: 1))
        #expect(YouTubePage.event(from: ["event": "time", "position": Double.nan, "duration": 9, "rate": 1]) == nil)
        #expect(YouTubePage.event(from: ["event": "other"]) == nil)
        #expect(YouTubePage.event(from: "ready") == nil)
    }
}
