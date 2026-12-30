import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
final class AutomaticDownloadsTests {
    private let url = URL(string: "https://example.com/feed")!
    private let root = URL.temporaryDirectory.appending(path: "AutomaticDownloadsTests-\(UUID().uuidString)")
    private let service = PodcastTestService()
    private let transport = DownloadTransportMock()
    private var files: DownloadFiles { DownloadFiles(root: root.appending(path: "Offline")) }

    isolated deinit { try? FileManager.default.removeItem(at: root) }

    private func makeStore() -> PodcastStore {
        PodcastStore(service: service, file: PodcastLibraryFile(url: root.appending(path: "podcasts.json")),
                     notifier: PodcastTestNotifier(), secrets: MemorySecretStore())
    }

    private func makeDownloads(
        announce: @escaping @MainActor (String) -> Void = { Issue.record("Automatic work spoke: \($0)") }
    ) -> Downloads {
        Downloads(files: files, transport: transport, capacity: { 10_000_000_000 },
                  validate: { _, _ in .playable(byteCount: 5) }, announce: announce)
    }

    private func document(_ days: ClosedRange<Int>) -> PodcastFetchResult {
        .document(PodcastFeedDocument(title: "Oddaja", episodes: days.reversed().map { day in
            let media = URL(string: "https://example.com/\(day).mp3")!
            return PodcastEpisode(
                id: PodcastEpisode.makeID(feedID: "example.com/feed", guid: "g\(day)", url: media, title: "E\(day)"),
                guid: "g\(day)", title: "E\(day)", mediaURL: media,
                published: Date(timeIntervalSince1970: Double(day) * 86_400), duration: 1000)
        }))
    }

    /// A followed podcast whose refresh has just found the given episodes.
    private func storeWaiting(for days: ClosedRange<Int>, rule: PodcastDownloadRule = PodcastDownloadRule()) async throws -> PodcastStore {
        await service.set(url, .success(document(1...1)))
        let store = makeStore()
        let feed = try await store.subscribe(to: url.absoluteString)
        store.configure(feed.id) {
            $0.downloadsAutomatically = true
            $0.downloads = rule
        }
        await service.set(url, .success(document(1...days.upperBound)))
        _ = await store.refreshAll()
        await store.flush()
        return store
    }

    private func finishAll(_ downloads: Downloads) async throws {
        for request in transport.started {
            let source = root.appending(path: "incoming-\(request.token)")
            try Data("ID3 test".utf8).write(to: source)
            await downloads.handle(.staged(token: request.token, try files.stage(source, token: request.token, mimeType: nil, source: nil)))
        }
        transport.started = []
    }

    @Test func episodesFoundBeforeARelaunchStillStartOnce() async throws {
        _ = try await storeWaiting(for: 2...3)
        let store = makeStore()
        let automatic = AutomaticDownloads(podcasts: store, downloads: makeDownloads(), limit: { nil })
        // Nothing may be lost when the app asks before the subscriptions are read.
        automatic.run(positions: [:], current: nil)
        #expect(transport.started.isEmpty)
        await store.load()
        automatic.run(positions: [:], current: nil)
        #expect(transport.started.map(\.title) == ["E3", "E2"])
        #expect(transport.started.allSatisfy { !$0.allowsCellular })
        await store.flush()

        let relaunched = makeStore()
        await relaunched.load()
        #expect(relaunched.pendingDownloads.isEmpty)
    }

    @Test func backgroundVisitRefreshesAndStartsWithoutTheInterface() async throws {
        let first = try await storeWaiting(for: 2...2)
        first.settleDownloads(Set(first.library.pendingDownloads))
        await first.flush()
        await service.set(url, .success(document(1...3)))
        let automatic = AutomaticDownloads(podcasts: makeStore(), downloads: makeDownloads(), limit: { nil })
        await automatic.runInBackground(positions: [:], current: nil)
        #expect(transport.started.map(\.title) == ["E3"])
    }

    @Test func fullLimitKeepsEpisodesWaiting() async throws {
        let store = try await storeWaiting(for: 2...3)
        let downloads = makeDownloads()
        // Each episode is expected to take 16 MB.
        AutomaticDownloads(podcasts: store, downloads: downloads, limit: { 20_000_000 }).run(positions: [:], current: nil)
        #expect(transport.started.map(\.title) == ["E3"])
        #expect(store.pendingDownloads.map(\.episode.title) == ["E2"])
        AutomaticDownloads(podcasts: store, downloads: downloads, limit: { nil }).run(positions: [:], current: nil)
        #expect(transport.started.map(\.title) == ["E3", "E2"])
    }

    @Test(arguments: ["https://example.com/1.mp3", "https://example.com/1.m3u8"])
    func anEpisodeWaitsUntilItsDownloadIsSaved(address: String) throws {
        let track = Track(title: "E1", url: try #require(URL(string: address)), kind: .episode, id: "podcast:1")
        let downloads = makeDownloads(announce: { _ in })
        // A file in place of the folder, so the list cannot be written.
        let folder = root.appending(path: "Offline")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try Data().write(to: folder)
        #expect(!downloads.startAutomatically(track, wifiOnly: false))
        #expect(downloads.records.isEmpty)
        try FileManager.default.removeItem(at: folder)
        #expect(downloads.startAutomatically(track, wifiOnly: false))
        #expect(makeDownloads().records.map(\.track.id) == [track.id])
    }

    @Test func onlyTheNewestAutomaticCopiesAreKept() async throws {
        let store = try await storeWaiting(for: 2...3, rule: PodcastDownloadRule(keepsLast: 2))
        var announcements: [String] = []
        let downloads = makeDownloads { announcements.append($0) }
        let automatic = AutomaticDownloads(podcasts: store, downloads: downloads, limit: { nil })
        automatic.run(positions: [:], current: nil)
        // The first episode was downloaded by the user.
        let feed = store.feeds[0]
        let first = try #require(feed.episodes.last)
        #expect(announcements.isEmpty)
        downloads.start(try #require(feed.track(for: first)))
        try await finishAll(downloads)

        await service.set(url, .success(document(1...5)))
        _ = await store.refreshAll()
        let started = try #require(store.feeds[0].episodes.last { $0.title == "E3" })
        // E3 is half heard, so it stays although two newer ones have arrived.
        automatic.run(positions: [started.id: 100], current: nil)
        #expect(Set(downloads.records.map(\.track.title)) == ["E5", "E4", "E3", "E1"])
        #expect(announcements == [String(localized: "Prenos se je začel.")])
    }

    @Test func heardCopyGoesButNotWhilePlayingAndNotWhenSavedAgain() async throws {
        let store = try await storeWaiting(for: 2...2, rule: PodcastDownloadRule(deletesAfterListening: true))
        var announcements: [String] = []
        let downloads = makeDownloads { announcements.append($0) }
        let automatic = AutomaticDownloads(podcasts: store, downloads: downloads, limit: { nil })
        let feed = store.feeds[0]
        // The older episode was heard before it was downloaded again.
        let old = try #require(feed.episodes.last)
        store.setPlayed(true, episodeID: old.id, feedID: feed.id)
        automatic.run(positions: [:], current: nil)
        #expect(announcements.isEmpty)
        downloads.start(try #require(feed.track(for: old)))
        try await finishAll(downloads)
        store.setPlayed(true, episodeID: feed.episodes[0].id, feedID: feed.id)
        automatic.run(positions: [:], current: feed.episodes[0].id)
        #expect(downloads.records.count == 2)
        automatic.run(positions: [:], current: nil)
        #expect(downloads.records.map(\.track.title) == ["E1"])
        #expect(announcements == [String(localized: "Prenos se je začel.")])
    }

    @Test func bulkRemovalDeletesFilesAndKeepsTheRest() async throws {
        let store = try await storeWaiting(for: 2...4)
        let downloads = makeDownloads()
        AutomaticDownloads(podcasts: store, downloads: downloads, limit: { nil }).run(positions: [:], current: nil)
        try await finishAll(downloads)
        let removed = downloads.completed.filter { $0.track.title != "E3" }
        let paths = removed.compactMap { downloads.localURL(for: $0.track) }
        #expect(downloads.remove(Set(removed.map(\.id))) == 2)
        #expect(paths.count == 2)
        #expect(paths.allSatisfy { !FileManager.default.fileExists(atPath: $0.path) })
        #expect(makeDownloads().items.map(\.title) == ["E3"])
    }
}
