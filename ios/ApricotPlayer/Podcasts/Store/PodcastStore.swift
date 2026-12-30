import Foundation
import Observation

/// The only owner of podcast subscriptions. Views and the app's background task share it.
@MainActor @Observable
final class PodcastStore {
    static let shared = PodcastStore()

    private(set) var library = PodcastLibrary()
    private(set) var isLoaded = false
    private(set) var refreshing: Set<String> = []
    private(set) var storageMessage: String?

    @ObservationIgnored let service: any PodcastService
    @ObservationIgnored private let file: PodcastLibraryFile
    @ObservationIgnored private let notifier: any PodcastNotifying
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var canSave = false

    init(service: any PodcastService = PodcastClient(), file: PodcastLibraryFile = PodcastLibraryFile(),
         notifier: any PodcastNotifying = PodcastNotifier()) {
        self.service = service
        self.file = file
        self.notifier = notifier
    }

    var feeds: [PodcastFeed] { library.feeds }
    var categories: [String] {
        Set(feeds.map(\.category).filter { !$0.isEmpty }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func feed(_ id: String) -> PodcastFeed? { library.feeds.first { $0.id == id } }

    // MARK: Storage

    func load() async {
        if isLoaded { return }
        if let loading { return await loading.value }
        let task = Task {
            do {
                library = try await file.load()
                canSave = true
                storageMessage = nil
            } catch {
                storageMessage = error.localizedDescription
                if case .damaged = error as? PodcastStorageError { canSave = true }
            }
            isLoaded = true
        }
        loading = task
        await task.value
        loading = nil
    }

    /// Retries after a temporary read or write failure.
    func retryStorage() async {
        if canSave {
            save()
            await flush()
        } else {
            isLoaded = false
            await load()
        }
    }

    /// Waits until the latest change is on disk.
    func flush() async { await saving?.value }

    private func save() {
        guard canSave else { return }
        revision += 1
        let snapshot = library
        let number = revision
        let previous = saving
        saving = Task {
            await previous?.value
            // Later changes include this one, so a burst writes only once.
            guard number == revision else { return }
            do {
                try await file.save(snapshot, revision: number)
                storageMessage = nil
            } catch {
                storageMessage = String(localized: "Sprememb pri podkastih ni bilo mogoče shraniti. Preveri prostor na telefonu.")
            }
        }
    }

    private func requireWritable() throws {
        if !canSave { throw PodcastStorageError.unreadable }
    }

    // MARK: Subscriptions

    /// Adds a typed feed address or an Apple Podcasts link. Nothing is saved when the feed cannot be read.
    @discardableResult
    func subscribe(to input: String, category: String = "") async throws -> PodcastFeed {
        await load()
        try requireWritable()
        guard var url = PodcastURL.userInput(input) else { throw PodcastError.invalidAddress }
        do {
            if let appleID = PodcastURL.appleID(url) { url = try await service.feedURL(appleID: appleID) }
            if let existing = feed(PodcastURL.key(url)) { throw PodcastError.alreadySubscribed(existing.title) }
            guard case .document(let document) = try await service.fetchFeed(url, etag: nil, lastModified: nil) else {
                throw PodcastError.invalidResponse
            }
            try Task.checkCancellation()
            return try subscribe(to: document, at: url, category: category)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PodcastError(error)
        }
    }

    /// Adds an already downloaded preview.
    @discardableResult
    func subscribe(to document: PodcastFeedDocument, at url: URL, category: String = "") throws -> PodcastFeed {
        try requireWritable()
        var feed = PodcastFeed(url: url, category: category, createdAt: .now)
        if let existing = self.feed(feed.id) { throw PodcastError.alreadySubscribed(existing.title) }
        _ = feed.apply(document, now: .now)
        library.feeds.append(feed)
        sortAndSave()
        return feed
    }

    func unsubscribe(_ id: String) {
        library.feeds.removeAll { $0.id == id }
        save()
    }

    func updateFeed(_ id: String, category: String, notifies: Bool, downloadsAutomatically: Bool) {
        change(id) {
            $0.category = category.trimmingCharacters(in: .whitespacesAndNewlines)
            $0.notifies = notifies
            $0.downloadsAutomatically = downloadsAutomatically
        }
        sortAndSave()
    }

    // MARK: Listening state

    func setPlayed(_ played: Bool, episodeID: String, feedID: String, position: Double? = nil) {
        change(feedID) { feed in
            guard let index = feed.episodes.firstIndex(where: { $0.id == episodeID }) else { return }
            feed.episodes[index].setPlayed(played, position: position)
        }
        save()
    }

    func markAllPlayed(_ feedID: String) {
        change(feedID) { feed in
            for index in feed.episodes.indices where !feed.episodes[index].isPlayed {
                feed.episodes[index].setPlayed(true, position: nil)
            }
        }
        save()
    }

    func clearNew(_ episodeID: String? = nil) {
        var changed = false
        for feed in library.feeds.indices {
            for episode in library.feeds[feed].episodes.indices
            where library.feeds[feed].episodes[episode].isNew
                && (episodeID == nil || library.feeds[feed].episodes[episode].id == episodeID) {
                library.feeds[feed].episodes[episode].isNew = false
                changed = true
            }
        }
        if changed { save() }
    }

    /// Call when the shared player reaches the end of a track. Other tracks are ignored.
    func playbackFinished(_ track: Track) {
        guard track.kind == .episode else { return }
        guard isLoaded else {
            // Playback can continue after a relaunch, before the podcast screen was opened.
            Task {
                await load()
                playbackFinished(track)
            }
            return
        }
        guard let feed = library.feeds.first(where: { $0.episodes.contains { $0.id == track.id } }) else { return }
        setPlayed(true, episodeID: track.id, feedID: feed.id)
    }

    /// Marks episodes whose saved position is practically at the end.
    func markFinished(positions: [String: Double]) {
        guard !positions.isEmpty else { return }
        var changes: [(feed: Int, episode: Int)] = []
        for (feedIndex, feed) in library.feeds.enumerated() {
            for (index, episode) in feed.episodes.enumerated()
            where !episode.isPlayed && episode.isFinished(at: positions[episode.id]) {
                changes.append((feedIndex, index))
            }
        }
        guard !changes.isEmpty else { return }
        for change in changes { library.feeds[change.feed].episodes[change.episode].setPlayed(true, position: nil) }
        save()
    }

    // MARK: Refresh

    /// Refreshes feeds that were not checked recently.
    func refreshIfStale(after interval: TimeInterval = 1800) async {
        await load()
        let ids = feeds.filter { ($0.lastChecked ?? .distantPast).addingTimeInterval(interval) < .now }.map(\.id)
        _ = await refresh(ids)
    }

    func refreshAll() async -> PodcastRefreshSummary {
        await load()
        return await refresh(feeds.map(\.id))
    }

    func refresh(_ ids: [String]) async -> PodcastRefreshSummary {
        // Without storage the same episodes would be announced again after every launch.
        guard canSave else { return PodcastRefreshSummary() }
        let targets = ids.compactMap(feed).filter { !refreshing.contains($0.id) }
        guard !targets.isEmpty else { return PodcastRefreshSummary() }
        refreshing.formUnion(targets.map(\.id))
        defer { refreshing.subtract(targets.map(\.id)) }
        var summary = PodcastRefreshSummary()
        let service = service

        await withTaskGroup(of: (String, Result<PodcastFetchResult, PodcastError>?).self) { group in
            var waiting = targets.makeIterator()
            func startNext() {
                guard let feed = waiting.next() else { return }
                let (id, url, etag, lastModified) = (feed.id, feed.url, feed.etag, feed.lastModified)
                group.addTask {
                    do {
                        return (id, .success(try await service.fetchFeed(url, etag: etag, lastModified: lastModified)))
                    } catch {
                        // A cancelled refresh says nothing about the feed.
                        return Task.isCancelled ? (id, nil) : (id, .failure(PodcastError(error)))
                    }
                }
            }
            for _ in 0..<4 { startNext() }
            while let (id, result) = await group.next() {
                if let result { await finish(id, result, summary: &summary) }
                if !Task.isCancelled { startNext() }
            }
        }
        sortAndSave()
        return summary
    }

    private func finish(_ id: String, _ result: Result<PodcastFetchResult, PodcastError>, summary: inout PodcastRefreshSummary) async {
        // The user may have unsubscribed in the meantime.
        guard var feed = feed(id) else { return }
        switch result {
        case .failure(let error):
            summary.failures += 1
            change(id) { $0.lastError = error.localizedDescription }
        case .success(.notModified):
            change(id) {
                $0.lastChecked = .now
                $0.lastError = ""
            }
        case .success(.document(let document)):
            let new = feed.apply(document, now: .now)
            change(id) { $0 = feed }
            summary.newEpisodes += new.count
            guard !new.isEmpty else { return }
            if feed.downloadsAutomatically {
                library.pendingDownloads += new.map(\.id).filter { !library.pendingDownloads.contains($0) }
            }
            if library.notificationsEnabled, feed.notifies {
                await notifier.notify(feedID: id, feedTitle: feed.title, episodes: PodcastFeed.newestFirst(new))
            }
        }
    }

    /// Hands automatic downloads to the shared download manager exactly once.
    func takePendingDownloads() -> [Track] {
        let ids = Set(library.pendingDownloads)
        guard !ids.isEmpty else { return [] }
        let tracks = library.feeds.flatMap { feed in
            feed.episodes.filter { ids.contains($0.id) }.compactMap(feed.track)
        }
        library.pendingDownloads = []
        save()
        return tracks
    }

    // MARK: Notifications

    func setNotificationsEnabled(_ enabled: Bool) async throws {
        if enabled, !(await notifier.requestPermission()) { throw PodcastError.notificationsDenied }
        library.notificationsEnabled = enabled
        save()
    }

    // MARK: Exchange

    /// Reads OPML or the desktop `rss_feeds.json`. Existing subscriptions are never removed;
    /// an episode played on either device becomes played.
    func importSubscriptions(_ data: Data) async throws -> PodcastImportSummary {
        await load()
        try requireWritable()
        let incoming = try await PodcastExchange.decode(data)
        var summary = PodcastImportSummary()
        for var feed in incoming {
            if let index = library.feeds.firstIndex(where: { $0.id == feed.id }) {
                library.feeds[index].mergeImported(feed)
                summary.existing += 1
            } else {
                feed.createdAt = feed.createdAt ?? .now
                library.feeds.append(feed)
                summary.added += 1
            }
        }
        sortAndSave()
        return summary
    }

    func exportSubscriptions(_ format: PodcastExchangeFormat) async throws -> Data {
        await load()
        return try await PodcastExchange.encode(library.feeds, as: format)
    }

    // MARK: Helpers

    private func change(_ id: String, _ body: (inout PodcastFeed) -> Void) {
        guard let index = library.feeds.firstIndex(where: { $0.id == id }) else { return }
        body(&library.feeds[index])
    }

    private func sortAndSave() {
        library.feeds.sort {
            let order = $0.title.localizedStandardCompare($1.title)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        save()
    }
}
