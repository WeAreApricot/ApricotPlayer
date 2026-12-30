import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
final class PodcastStoreTests {
    private let url = URL(string: "https://example.com/feed")!
    private let folder = URL.temporaryDirectory.appending(path: "PodcastStoreTests-\(UUID().uuidString)")
    private let service = PodcastTestService()
    private let notifier = PodcastTestNotifier()
    private let secrets = MemorySecretStore()

    deinit { try? FileManager.default.removeItem(at: folder) }

    private var fileURL: URL { folder.appending(path: "podcasts.json") }

    private func makeStore() -> PodcastStore {
        PodcastStore(service: service, file: PodcastLibraryFile(url: fileURL), notifier: notifier, secrets: secrets)
    }

    private func document(_ days: [Int], title: String = "Oddaja") -> PodcastFetchResult {
        var document = PodcastFeedDocument(title: title)
        document.episodes = days.map { day in
            let media = URL(string: "https://example.com/\(day).mp3")!
            return PodcastEpisode(
                id: PodcastEpisode.makeID(feedID: "example.com/feed", guid: "g\(day)", url: media, title: "E\(day)"),
                guid: "g\(day)", title: "E\(day)", mediaURL: media,
                published: Date(timeIntervalSince1970: Double(day) * 86_400), duration: 1000)
        }
        return .document(document)
    }

    @Test func subscriptionsAndPlayedStateSurviveRestart() async throws {
        await service.set(url, .success(document([1, 2])))
        let store = makeStore()
        let feed = try await store.subscribe(to: "example.com/feed", category: " Novice ")
        store.setPlayed(true, episodeID: feed.episodes[0].id, feedID: feed.id)
        await store.flush()

        let restarted = makeStore()
        await restarted.load()
        #expect(restarted.feeds == store.feeds)
        #expect(restarted.feeds.first?.category == "Novice")
        #expect(restarted.feeds.first?.episodes.map(\.isPlayed) == [true, false])
        #expect(restarted.feeds.first?.episodes.contains(where: \.isNew) == false)
    }

    @Test func togglingSubscriptionRestoresPlayedEpisodesAndSettings() async throws {
        await service.set(url, .success(document([1, 2])))
        let store = makeStore()
        let feed = try await store.subscribe(to: "example.com/feed", category: "Novice")
        store.setPlayed(true, episodeID: feed.episodes[0].id, feedID: feed.id)
        let previous = try #require(store.feed(feed.id))
        store.unsubscribe(feed.id)
        #expect(store.feed(feed.id) == nil)
        try store.resubscribe(previous)
        await store.flush()
        let restarted = makeStore()
        await restarted.load()
        #expect(restarted.feeds == [previous])
    }

    @Test func refreshFindsOnlyLaterEpisodesAndKeepsState() async throws {
        await service.set(url, .success(document([5, 4])))
        let store = makeStore()
        let feed = try await store.subscribe(to: url.absoluteString)
        store.setPlayed(true, episodeID: feed.episodes[0].id, feedID: feed.id)
        try await store.setNotificationsEnabled(true)
        store.configure(feed.id) { $0.downloadsAutomatically = true }

        // Episode 1 is an extended back catalogue; episode 4 left the feed.
        await service.set(url, .success(document([6, 5, 1])))
        let summary = await store.refreshAll()
        let refreshed = try #require(store.feeds.first)
        #expect(summary == PodcastRefreshSummary(newEpisodes: 1, failures: 0))
        #expect(refreshed.episodes.map(\.title) == ["E6", "E5", "E4", "E1"])
        #expect(refreshed.episodes.map(\.isNew) == [true, false, false, false])
        #expect(refreshed.episodes[1].isPlayed)
        #expect(await notifier.delivered == [["E6"]])
        #expect(store.pendingDownloads.map(\.episode.title) == ["E6"])

        _ = await store.refreshAll()
        #expect(await notifier.delivered.count == 1)
    }

    @Test func movedAudioFileKeepsEpisodeIdentity() async throws {
        await service.set(url, .success(document([1])))
        let store = makeStore()
        let original = try await store.subscribe(to: url.absoluteString).episodes[0]
        var moved = original
        moved.mediaURL = URL(string: "https://cdn.example.com/new.mp3")
        await service.set(url, .success(.document(PodcastFeedDocument(title: "Oddaja", episodes: [moved]))))
        _ = await store.refreshAll()
        #expect(store.feeds[0].episodes.map(\.id) == [original.id])
        #expect(store.feeds[0].episodes[0].mediaURL == moved.mediaURL)
    }

    @Test func failedRefreshKeepsEpisodes() async throws {
        await service.set(url, .success(document([1])))
        let store = makeStore()
        try await store.subscribe(to: url.absoluteString)
        await service.set(url, .failure(.offline))
        #expect(await store.refreshAll().failures == 1)
        #expect(store.feeds[0].episodes.count == 1)
        #expect(!store.feeds[0].lastError.isEmpty)
        await service.set(url, .success(.notModified))
        _ = await store.refreshAll()
        #expect(store.feeds[0].lastError.isEmpty)
    }

    @Test func duplicateSubscriptionIsRejected() async throws {
        await service.set(url, .success(document([1])))
        let store = makeStore()
        try await store.subscribe(to: url.absoluteString)
        await #expect(throws: PodcastError.alreadySubscribed("Oddaja")) {
            try await store.subscribe(to: "http://EXAMPLE.com/feed/")
        }
    }

    @Test func applePodcastsLinkFindsTheFeed() async throws {
        await service.set(url, .success(document([1])))
        await service.setDirectoryFeed(url)
        let store = makeStore()
        let feed = try await store.subscribe(to: "https://podcasts.apple.com/si/podcast/oddaja/id123456")
        #expect(feed.url == url)
    }

    @Test func importMergesPlayedStateWithoutRemovingSubscriptions() async throws {
        await service.set(url, .success(document([1, 2])))
        let store = makeStore()
        try await store.subscribe(to: url.absoluteString, category: "Moja")
        let data = Data("""
        [{"title":"Oddaja","url":"https://example.com/feed","category":"Druga","speed_preset":1.5,
        "items":[{"title":"E1","url":"https://example.com/1.mp3","guid":"g1","played":true}]},
        {"title":"Nova","url":"https://example.com/other"}]
        """.utf8)
        #expect(try await store.importSubscriptions(data) == PodcastImportSummary(added: 1, existing: 1))
        let feed = try #require(store.feed("example.com/feed"))
        #expect(feed.category == "Moja")
        #expect(feed.extra["speed_preset"]?.number == 1.5)
        #expect(feed.episodes.map(\.isPlayed) == [false, true])
    }

    @Test func positionAtTheEndMarksPlayedUntilTheUserDecidesOtherwise() async throws {
        await service.set(url, .success(document([1])))
        let store = makeStore()
        let feed = try await store.subscribe(to: url.absoluteString)
        let id = feed.episodes[0].id
        store.markFinished(positions: [id: 500])
        #expect(!store.feeds[0].episodes[0].isPlayed)
        store.markFinished(positions: [id: 990])
        #expect(store.feeds[0].episodes[0].isPlayed)
        store.setPlayed(false, episodeID: id, feedID: feed.id, position: 990)
        store.markFinished(positions: [id: 990])
        #expect(!store.feeds[0].episodes[0].isPlayed)
    }

    @Test(.timeLimit(.minutes(1))) func finishedPlaybackMarksTheEpisodeAfterARelaunch() async throws {
        await service.set(url, .success(document([1])))
        let store = makeStore()
        let feed = try await store.subscribe(to: url.absoluteString)
        await store.flush()
        let restarted = makeStore()
        restarted.playbackFinished(try #require(feed.track(for: feed.episodes[0])))
        await restarted.load()
        while restarted.feeds[0].episodes[0].isPlayed == false { try await Task.sleep(for: .milliseconds(1)) }
    }

    @Test func damagedLibraryIsKeptAside() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data("poškodovano".utf8).write(to: fileURL)
        let store = makeStore()
        await store.load()
        #expect(store.storageMessage != nil)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        #expect(files.contains { $0.hasPrefix("podcasts-damaged-") })
    }

    @Test func newerLibraryIsNeverOverwritten() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let original = Data(#"{"version":99,"feeds":"nova oblika"}"#.utf8)
        try original.write(to: fileURL)
        await service.set(url, .success(document([1])))
        let store = makeStore()
        await #expect(throws: PodcastStorageError.self) { try await store.subscribe(to: "https://example.com/feed") }
        await store.flush()
        #expect(try Data(contentsOf: fileURL) == original)
    }

    @Test func loginStaysOutOfTheLibraryAndTheAddress() async throws {
        await service.set(url, .success(document([1])))
        let store = makeStore()
        let feed = try await store.subscribe(to: "https://ana:skrito@example.com/feed")
        await store.flush()
        let saved = String(decoding: try Data(contentsOf: fileURL), as: UTF8.self)
        #expect(feed.url == url)
        #expect(!saved.contains("skrito"))
        #expect(!saved.contains("ana"))

        let restarted = makeStore()
        _ = await restarted.refreshAll()
        #expect(await service.logins.last == PodcastLogin(user: "ana", password: "skrito"))
        let own = try #require(feed.track(for: feed.episodes[0]))
        #expect(restarted.authorization(for: own) != nil)
        var foreign = feed.episodes[0]
        foreign.mediaURL = URL(string: "https://elsewhere.example/1.mp3")
        let elsewhere = try #require(feed.track(for: foreign))
        #expect(restarted.authorization(for: elsewhere) == nil)
        #expect(restarted.mediaLogin(for: own, at: try #require(URL(string: "https://elsewhere.example/1.mp3"))) == nil)
        restarted.unsubscribe(feed.id)
        #expect(try secrets.read(PodcastLogin.secretKey(feed.id)) == nil)
    }

    @Test func aPodcastThatHadALoginStaysPrivateUntilItOpensWithoutOne() async throws {
        await service.set(url, .success(document([1])))
        let store = makeStore()
        let login = PodcastLogin(user: "ana", password: "skrito")
        let feed = try await store.subscribe(to: url.absoluteString, login: login)
        let episode = try #require(feed.track(for: feed.episodes[0]))
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        fixture.library.history = [episode]

        /// Neither a backup nor a sync may take the episode along.
        func isPrivate(_ store: PodcastStore) -> Bool {
            var contents = PhoneContents(podcasts: store.library)
            contents.library.history = [episode]
            let phone = PhoneData(
                library: fixture.library, feeds: store.feeds, formerLoginFeeds: store.library.formerLoginFeeds ?? []
            )
            let inBackup = contents.withoutPrivateItems().contents.library.history
            let inSync = phone.snapshot(hiding: phone.privateAddresses).records[.history] ?? [:]
            return inBackup.isEmpty && inSync.isEmpty
        }

        store.unsubscribe(feed.id)
        await store.flush()
        let restarted = makeStore()
        await restarted.load()
        #expect(isPrivate(restarted))

        try await restarted.subscribe(to: url.absoluteString, login: login)
        try restarted.removeLogin(feedID: feed.id)
        #expect(isPrivate(restarted))
        await service.set(url, .failure(PodcastError.invalidResponse))
        _ = await restarted.refreshAll()
        #expect(isPrivate(restarted))
        // A restore from before the subscription keeps it private, too.
        try await restarted.replace(with: PodcastLibrary())
        #expect(isPrivate(restarted))

        await service.set(url, .success(document([1])))
        try await restarted.subscribe(to: url.absoluteString)
        _ = await restarted.refreshAll()
        #expect(!isPrivate(restarted))
    }

    @Test func onlyThePodcastServerGetsTheLoginAndOnlyOnce() throws {
        let login = PodcastLogin(user: "ana", password: "skrito")
        func answer(_ host: String, port: Int = 443, scheme: String = "https", failures: Int = 0) -> URLCredential? {
            login.credential(
                for: URLProtectionSpace(host: host, port: port, protocol: scheme, realm: "x", authenticationMethod: NSURLAuthenticationMethodHTTPBasic),
                origin: url, failures: failures
            )
        }
        #expect(answer("example.com")?.password == "skrito")
        #expect(answer("cdn.example.com") == nil)
        #expect(answer("example.com", port: 8443) == nil)
        #expect(answer("example.com", port: 80, scheme: "http") == nil)
        #expect(answer("example.com", failures: 1) == nil)
    }

    @Test func olderEpisodesAreMarkedWithoutTheChosenOne() async throws {
        await service.set(url, .success(document([1, 2, 3, 4])))
        let store = makeStore()
        let feed = try await store.subscribe(to: url.absoluteString)
        #expect(store.markOlderPlayed(than: feed.episodes[1].id, feedID: feed.id) == 2)
        #expect(store.feeds[0].episodes.map(\.isPlayed) == [false, false, true, true])
    }

    @Test func deniedPermissionLeavesNotificationsOff() async {
        let store = PodcastStore(service: service, file: PodcastLibraryFile(url: fileURL), notifier: PodcastTestNotifier(allows: false))
        await store.load()
        await #expect(throws: PodcastError.notificationsDenied) { try await store.setNotificationsEnabled(true) }
        #expect(!store.library.notificationsEnabled)
    }
}
