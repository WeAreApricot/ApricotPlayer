import Foundation
import Observation

/// The only owner of podcast subscriptions. Views and the app's background task share it.
@MainActor @Observable
final class PodcastStore {
    static let shared = PodcastStore(report: { feed, episodes in
        NoticeCenter.shared.add(episodes.map { AppNotice(episode: $0, feedTitle: feed.title) })
    })

    private(set) var library = PodcastLibrary()
    /// A snapshot from an open page must not survive an erase or restore.
    private(set) var libraryGeneration = UUID()
    private(set) var isLoaded = false
    private(set) var refreshing: Set<String> = []
    private(set) var storageMessage: String?
    /// New episodes of all podcasts, newest first. Kept ready, because the start screen shows them.
    private(set) var newEpisodes: [PodcastEpisodeContext] = []

    @ObservationIgnored let service: any PodcastService
    @ObservationIgnored private let file: PodcastLibraryFile
    @ObservationIgnored private let notifier: any PodcastNotifying
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private let report: @MainActor (PodcastFeed, [PodcastEpisode]) -> Void
    @ObservationIgnored private var loading: Task<Void, Never>?
    @ObservationIgnored private var saving: Task<Void, Never>?
    @ObservationIgnored private var revision = 0
    @ObservationIgnored private var canSave = false

    init(service: any PodcastService = PodcastClient(), file: PodcastLibraryFile = PodcastLibraryFile(),
         notifier: any PodcastNotifying = PodcastNotifier(), secrets: any SecretStore = KeychainSecretStore(),
         report: @escaping @MainActor (PodcastFeed, [PodcastEpisode]) -> Void = { _, _ in }) {
        self.service = service
        self.file = file
        self.notifier = notifier
        self.secrets = secrets
        self.report = report
    }

    var feeds: [PodcastFeed] { library.feeds }
    var categories: [String] {
        Set(feeds.map(\.category).filter { !$0.isEmpty }).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    func feed(_ id: String) -> PodcastFeed? { library.feeds.first { $0.id == id } }

    /// Finds an episode with its podcast. The identifier usually names the podcast itself.
    func context(of episodeID: String) -> PodcastEpisodeContext? {
        func find(in feed: PodcastFeed) -> PodcastEpisodeContext? {
            feed.episodes.first { $0.id == episodeID }.map { PodcastEpisodeContext($0, feed: feed) }
        }
        if let id = PodcastEpisode.feedID(of: episodeID), let feed = feed(id), let found = find(in: feed) { return found }
        return library.feeds.lazy.compactMap(find).first
    }

    func context(of track: Track) -> PodcastEpisodeContext? { track.kind == .episode ? context(of: track.id) : nil }

    /// The present state of the given episodes, newest first.
    func contexts(of ids: Set<String>) -> [PodcastEpisodeContext] {
        guard !ids.isEmpty else { return [] }
        var found: [PodcastEpisodeContext] = []
        for feed in library.feeds {
            for episode in feed.episodes where ids.contains(episode.id) { found.append(PodcastEpisodeContext(episode, feed: feed)) }
        }
        return found.sorted { ($0.episode.published ?? .distantPast) > ($1.episode.published ?? .distantPast) }
    }

    // MARK: Storage

    func load() async {
        if isLoaded { return }
        if let loading { return await loading.value }
        let task = Task {
            do {
                library = try await file.load()
                canSave = true
                storageMessage = nil
                updateNewEpisodes()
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
        updateNewEpisodes()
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

    private func updateNewEpisodes() {
        var found: [PodcastEpisodeContext] = []
        for feed in library.feeds {
            for episode in feed.episodes where episode.isNew && !episode.isPlayed {
                found.append(PodcastEpisodeContext(episode, feed: feed))
            }
        }
        found.sort { ($0.episode.published ?? .distantPast) > ($1.episode.published ?? .distantPast) }
        if found != newEpisodes { newEpisodes = found }
    }

    private func requireWritable() throws {
        if !canSave { throw PodcastStorageError.unreadable }
    }

    // MARK: Subscriptions

    /// Adds a typed feed address or an Apple Podcasts link. Nothing is saved when the feed cannot be read.
    @discardableResult
    func subscribe(to input: String, category: String = "", login typedLogin: PodcastLogin? = nil) async throws -> PodcastFeed {
        await load()
        try requireWritable()
        let (input, addressLogin) = PodcastLogin.split(input)
        let login = typedLogin ?? addressLogin
        guard var url = PodcastURL.userInput(input) else { throw PodcastError.invalidAddress }
        do {
            if let appleID = PodcastURL.appleID(url) { url = try await service.feedURL(appleID: appleID) }
            if let existing = feed(PodcastURL.key(url)) { throw PodcastError.alreadySubscribed(existing.title) }
            guard case .document(let document) = try await service.fetchFeed(url, etag: nil, lastModified: nil, login: login) else {
                throw PodcastError.invalidResponse
            }
            try Task.checkCancellation()
            return try subscribe(to: document, at: url, category: category, login: login)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw PodcastError(error)
        }
    }

    /// Adds an already downloaded preview.
    @discardableResult
    func subscribe(to document: PodcastFeedDocument, at url: URL, category: String = "", login: PodcastLogin? = nil) throws -> PodcastFeed {
        try requireWritable()
        var feed = PodcastFeed(url: url, category: category, createdAt: .now)
        if let existing = self.feed(feed.id) { throw PodcastError.alreadySubscribed(existing.title) }
        if let login { try saveLogin(login, for: &feed) }
        _ = feed.apply(document, now: .now)
        library.feeds.append(feed)
        sortAndSave()
        return feed
    }

    /// Reverses an unsubscribe while its page stays open without fetching the feed or losing played flags.
    func resubscribe(_ previous: PodcastFeed) throws {
        try requireWritable()
        guard previous.hasLogin != true else { throw PodcastError.loginNotSaved }
        guard feed(previous.id) == nil else { return }
        library.feeds.append(previous)
        sortAndSave()
    }

    func unsubscribe(_ id: String) {
        if feed(id)?.hasLogin == true {
            try? secrets.remove(PodcastLogin.secretKey(id))
            rememberLogin(of: id)
        }
        library.feeds.removeAll { $0.id == id }
        save()
    }

    /// Changes the user's own choices of one podcast.
    func configure(_ id: String, _ edit: (inout PodcastFeed) -> Void) {
        change(id) {
            edit(&$0)
            $0.category = $0.category.trimmingCharacters(in: .whitespacesAndNewlines)
        }
        sortAndSave()
    }

    // MARK: Logins

    func setLogin(_ login: PodcastLogin, feedID: String) throws {
        guard var feed = feed(feedID) else { return }
        try saveLogin(login, for: &feed)
        change(feedID) { $0.hasLogin = true }
        save()
    }

    func removeLogin(feedID: String) throws {
        do { try secrets.remove(PodcastLogin.secretKey(feedID)) } catch { throw PodcastError.loginNotSaved }
        if feed(feedID)?.hasLogin == true { rememberLogin(of: feedID) }
        change(feedID) {
            $0.hasLogin = nil
            // The next refresh asks for the whole feed, which shows whether it opens without the login.
            $0.etag = nil
            $0.lastModified = nil
        }
        save()
    }

    private func rememberLogin(of id: String) {
        library.formerLoginFeeds = (library.formerLoginFeeds ?? []).union([id])
    }

    /// The header for audio on the same server as a private feed. It must never be saved or logged.
    func authorization(for track: Track) -> String? { mediaLogin(for: track)?.authorization }

    /// The answer to the audio server when the system player asks who is listening.
    func mediaLogin(for track: Track, at url: URL) -> MediaLogin? {
        guard url.isSecure, url.hasSameOrigin(as: track.requestURL) else { return nil }
        return mediaLogin(for: track).map { MediaLogin($0, for: url) }
    }

    func mediaLogin(for track: Track) -> PodcastLogin? {
        guard track.kind == .episode, let id = PodcastEpisode.feedID(of: track.id), let feed = feed(id),
              track.requestURL.scheme?.lowercased() == "https",
              track.requestURL.hasSameOrigin(as: PodcastClient.secureVariant(of: feed.url) ?? feed.url) else { return nil }
        return login(of: feed)
    }

    private func saveLogin(_ login: PodcastLogin, for feed: inout PodcastFeed) throws {
        do {
            try secrets.write(JSONEncoder().encode(login), for: PodcastLogin.secretKey(feed.id))
        } catch {
            throw PodcastError.loginNotSaved
        }
        feed.hasLogin = true
    }

    private func login(of feed: PodcastFeed) -> PodcastLogin? {
        guard feed.hasLogin == true, let data = try? secrets.read(PodcastLogin.secretKey(feed.id)) else { return nil }
        return try? JSONDecoder().decode(PodcastLogin.self, from: data)
    }

    // MARK: Listening state

    func setPlayed(_ played: Bool, episodeID: String, feedID: String, position: Double? = nil) {
        change(feedID) { feed in
            guard let index = feed.episodes.firstIndex(where: { $0.id == episodeID }) else { return }
            feed.episodes[index].setPlayed(played, position: position)
        }
        save()
    }

    func setAllPlayed(_ played: Bool, feedID: String, positions: [String: Double] = [:]) {
        change(feedID) { feed in
            for index in feed.episodes.indices where feed.episodes[index].isPlayed != played {
                feed.episodes[index].setPlayed(played, position: positions[feed.episodes[index].id])
            }
        }
        save()
    }

    /// Marks everything published before the episode and returns how many episodes changed.
    func markOlderPlayed(than episodeID: String, feedID: String) -> Int {
        var count = 0
        change(feedID) { feed in
            // Episodes are stored newest first.
            guard let position = feed.episodes.firstIndex(where: { $0.id == episodeID }) else { return }
            for index in feed.episodes.indices where index > position && !feed.episodes[index].isPlayed {
                feed.episodes[index].setPlayed(true, position: nil)
                count += 1
            }
        }
        if count > 0 { save() }
        return count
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

        await withTaskGroup(of: (String, Bool, Result<PodcastFetchResult, PodcastError>?).self) { group in
            var waiting = targets.makeIterator()
            @MainActor func startNext() {
                guard let feed = waiting.next() else { return }
                // An unchanged feed is read in full once after the parser learns something new.
                let isCurrent = feed.parserRevision == PodcastFeed.currentParserRevision
                let (id, url, etag, lastModified) = (feed.id, feed.url, isCurrent ? feed.etag : nil, isCurrent ? feed.lastModified : nil)
                let login = login(of: feed)
                let isOpen = feed.hasLogin != true
                group.addTask {
                    do {
                        return (id, isOpen, .success(try await service.fetchFeed(url, etag: etag, lastModified: lastModified, login: login)))
                    } catch {
                        // A cancelled refresh says nothing about the feed.
                        return Task.isCancelled ? (id, isOpen, nil) : (id, isOpen, .failure(PodcastError(error)))
                    }
                }
            }
            for _ in 0..<6 { startNext() }
            while let (id, isOpen, result) = await group.next() {
                // Only a feed that answers without a login is public again.
                if isOpen, case .success? = result { library.formerLoginFeeds?.remove(id) }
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
            if feed.notifies { report(feed, PodcastFeed.newestFirst(new)) }
            if library.notificationsEnabled, feed.notifies {
                await notifier.notify(feedID: id, feedTitle: feed.title, episodes: PodcastFeed.newestFirst(new))
            }
        }
    }

    /// Episodes that wait for the download manager, newest first within each podcast.
    var pendingDownloads: [(feed: PodcastFeed, episode: PodcastEpisode)] {
        let ids = Set(library.pendingDownloads)
        guard !ids.isEmpty else { return [] }
        return library.feeds.flatMap { feed in feed.episodes.filter { ids.contains($0.id) }.map { (feed, $0) } }
    }

    /// Forgets episodes only after the download manager has saved them, so none is lost when the app is closed.
    func settleDownloads(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        library.pendingDownloads.removeAll(where: ids.contains)
        save()
    }

    // MARK: Notifications

    func setNotificationsEnabled(_ enabled: Bool) async throws {
        if enabled, !(await notifier.requestPermission()) { throw PodcastError.notificationsDenied }
        library.notificationsEnabled = enabled
        save()
    }

    func setRefreshesOnLaunch(_ enabled: Bool) {
        library.refreshesOnLaunch = enabled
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
        // The addresses of episodes stay private after the login is removed.
        let former = library.formerLoginFeeds ?? []
        let feeds = library.feeds.map { feed in
            var feed = feed
            if former.contains(feed.id) { feed.episodes = [] }
            return feed
        }
        return try await PodcastExchange.encode(feeds, as: format)
    }

    // MARK: Backup

    /// Throws when the subscriptions could not be read, so a backup is never silently empty.
    func contents() async throws -> PodcastLibrary {
        await load()
        try requireWritable()
        return library
    }

    func replace(with value: PodcastLibrary) async throws {
        await load()
        try requireWritable()
        // A restore, or its undo, never makes private episodes public.
        var value = value
        let former = library.loginFeeds.subtracting(value.feeds.filter { $0.hasLogin == true }.map(\.id))
        if !former.isEmpty { value.formerLoginFeeds = former.union(value.formerLoginFeeds ?? []) }
        libraryGeneration = UUID()
        library = value
        sortAndSave()
        await flush()
        if storageMessage != nil { throw SyncError.localStorage }
    }

    /// Also works when the file could not be read, because the user asked to delete it.
    func erase() async throws {
        await load()
        for feed in library.feeds { unsubscribe(feed.id) }
        // Everything goes, also what tells which podcasts had a login.
        library.formerLoginFeeds = nil
        canSave = true
        try await replace(with: PodcastLibrary())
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
