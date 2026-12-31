import Accessibility
import Foundation
import Observation

/// Keeps offline copies of tracks. Transfers continue in the system process while the app is suspended.
@MainActor
@Observable
final class Downloads {
    static let shared = Downloads()
    /// Counted toward the limit until the server tells the size.
    private static let assumedSize: Int64 = 60_000_000

    /// Space left free for the system and for the library itself.
    static let reservedCapacity: Int64 = 100_000_000

    private(set) var records: [DownloadRecord] = []
    /// Kept apart from `records`, because it changes often and is never saved.
    private(set) var progress: [UUID: DownloadProgress] = [:]
    /// Why the last request was not carried out. Stays readable until dismissed.
    var message: String?

    @ObservationIgnored private let files: DownloadFiles
    @ObservationIgnored private let transport: any DownloadTransport
    @ObservationIgnored private let capacity: @MainActor () -> Int64?
    @ObservationIgnored private let validate: @Sendable (URL, DownloadMedium) async -> DownloadValidation
    @ObservationIgnored private let announce: @MainActor (String) -> Void
    @ObservationIgnored private let login: @MainActor (Track) -> PodcastLogin?
    /// Reads the podcasts, which a launch in the background has not done yet.
    @ObservationIgnored private let preparesLogins: @MainActor () async -> Void
    /// Called once when a transfer ends with a saved copy or a failure.
    @ObservationIgnored private let report: @MainActor (DownloadRecord) -> Void
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var backgroundCompletions: [String: [() -> Void]] = [:]
    @ObservationIgnored private var finishedSessions: Set<String> = []

    convenience init() {
        let files = DownloadFiles(root: .applicationSupportDirectory.appending(path: "Offline", directoryHint: .isDirectory))
        self.init(
            files: files, transport: URLSessionDownloadTransport(files: files),
            capacity: { files.availableCapacity() }, validate: DownloadValidator.validate,
            announce: { AccessibilityNotification.Announcement($0).post() },
            login: { PodcastStore.shared.mediaLogin(for: $0) },
            preparesLogins: { await PodcastStore.shared.load() }, report: DownloadNotices.report
        )
    }

    init(
        files: DownloadFiles, transport: any DownloadTransport,
        capacity: @escaping @MainActor () -> Int64?,
        validate: @escaping @Sendable (URL, DownloadMedium) async -> DownloadValidation,
        announce: @escaping @MainActor (String) -> Void,
        login: @escaping @MainActor (Track) -> PodcastLogin? = { _ in nil },
        preparesLogins: @escaping @MainActor () async -> Void = {},
        report: @escaping @MainActor (DownloadRecord) -> Void = { _ in }
    ) {
        self.files = files
        self.transport = transport
        self.capacity = capacity
        self.validate = validate
        self.announce = announce
        self.login = login
        self.preparesLogins = preparesLogins
        self.report = report
        load()
        // Asked for each transfer, so it also works after the system continued one without the app.
        transport.answerLogins { [weak self] token in
            await self?.preparesLogins()
            guard let self, let record = records.first(where: { $0.token == token }),
                  let login = login(record.track) else { return nil }
            return (login, record.track.requestURL)
        }
        let events = transport.events
        Task { [weak self] in
            await self?.reconcile()
            for await event in events { await self?.handle(event) }
        }
    }

    // MARK: Reading

    /// Tracks with a complete copy on the device, newest first.
    var items: [Track] { completed.map(\.track) }

    var active: [DownloadRecord] { records.filter { $0.state == .downloading } }
    var attention: [DownloadRecord] { records.filter(\.needsAttention) }
    var completed: [DownloadRecord] {
        records.filter { $0.state == .completed }
            .sorted { ($0.completedAt ?? .distantPast) > ($1.completedAt ?? .distantPast) }
    }

    var usedCapacity: Int64 { completed.reduce(0) { $0 + ($1.byteCount ?? 0) } }
    var availableCapacity: Int64? { capacity() }

    func localURL(for track: Track) -> URL? {
        records.first { $0.track.id == track.id && $0.state == .completed }.flatMap(files.url(for:))
    }

    // MARK: Commands

    func start(_ track: Track) {
        guard ensureLoaded() else { return }
        let medium: DownloadMedium
        do {
            medium = try DownloadPolicy.medium(for: track)
        } catch {
            // Rejected addresses are not saved, because live sources can contain private credentials.
            show(error.explanation)
            return
        }
        guard let index = records.firstIndex(where: { $0.track.id == track.id }) else {
            records.append(DownloadRecord(track: track, medium: medium, state: .cancelled))
            begin(at: records.count - 1)
            return
        }
        switch records[index].state {
        case .downloading:
            announce(String(localized: "Prenos že poteka."))
        case .completed where files.url(for: records[index]) != nil:
            announce(String(localized: "Vsebina je že prenesena."))
        default:
            // A podcast can publish a new address for the same episode.
            if records[index].track.url != track.url {
                files.removeResumeData(for: records[index].id)
                records[index].medium = medium
                records[index].hasAuthorizedHLS = false
            }
            records[index].track = track
            records[index].isAutomatic = nil
            dropWifiRule(at: index)
            begin(at: index)
        }
    }

    /// Starts a copy requested by a podcast's rule, without speaking. Returns `false` when the list
    /// could not be saved, so the caller keeps the episode and tries again later.
    func startAutomatically(_ track: Track, wifiOnly: Bool) -> Bool {
        guard loadQuietly() else { return false }
        guard records.contains(where: { $0.track.id == track.id }) == false,
              let medium = try? DownloadPolicy.medium(for: track) else { return true }
        var record = DownloadRecord(track: track, medium: medium, state: .cancelled)
        record.isAutomatic = true
        record.wifiOnly = wifiOnly ? true : nil
        records.append(record)
        if begin(at: records.count - 1, isQuiet: true) { return true }
        records.removeLast()
        return false
    }

    /// Restarts a transfer that waits for Wi-Fi so it may also use mobile data.
    func allowCellular(_ id: UUID) async {
        guard let index = index(of: id), records[index].state == .downloading, records[index].wifiOnly == true,
              let token = records[index].token else { return }
        records[index].state = .cancelled
        records[index].token = nil
        dropWifiRule(at: index)
        // The received part belongs to a request limited to Wi-Fi.
        _ = await transport.cancel(token)
        guard let index = self.index(of: id), records[index].state == .cancelled else { return }
        begin(at: index)
    }

    /// Space used or expected by automatic downloads, for their limit.
    var automaticCapacity: Int64 {
        records.filter { $0.isAutomatic == true }.reduce(0) { total, record in
            switch record.state {
            case .completed: total + (record.byteCount ?? 0)
            case .downloading: total + (progress[record.id]?.expected ?? Self.expectedSize(of: record.track))
            default: total
            }
        }
    }

    /// About 128 kbit/s, which is common for speech.
    static func expectedSize(of track: Track) -> Int64 {
        track.duration.map { Int64(min(max($0, 0), 360_000) * 16_000) } ?? assumedSize
    }

    func retry(_ id: UUID) {
        guard ensureLoaded(), let index = index(of: id), records[index].canRetry else { return }
        begin(at: index)
    }

    /// Called only after the listener confirms the right to save the stream.
    func authorizeHLS(_ id: UUID) {
        guard ensureLoaded(), let index = index(of: id), records[index].state == .awaitingAuthorization else { return }
        records[index].hasAuthorizedHLS = true
        begin(at: index)
    }

    /// Stops the transfer and keeps the received part when the server can continue it.
    func cancel(_ id: UUID) async {
        guard let index = index(of: id), records[index].state == .downloading,
              let token = records[index].token else { return }
        records[index].state = .cancelled
        records[index].token = nil
        progress[id] = nil
        persist()
        let data = await transport.cancel(token)
        // The listener may have retried or removed the download in the meantime.
        if let data, let index = self.index(of: id), records[index].state == .cancelled {
            files.saveResumeData(data, for: id)
        }
    }

    /// Removes only the local copy. The library, position and bookmarks belong to `Library`.
    func remove(_ id: UUID) {
        guard ensureLoaded(), let index = index(of: id) else { return }
        let record = records.remove(at: index)
        guard persist() else {
            records.insert(record, at: index)
            return
        }
        progress[id] = nil
        if record.state == .downloading, let token = record.token {
            Task { _ = await transport.cancel(token) }
        }
        deleteFiles(of: record)
    }

    func removeCompleted() { remove(Set(completed.map(\.id))) }

    /// Removes several local copies with one saved change. Returns how many were removed.
    @discardableResult
    func remove(_ ids: Set<UUID>) -> Int {
        guard ids.isEmpty == false, ensureLoaded() else { return 0 }
        let removed = records.filter { ids.contains($0.id) }
        let previous = records
        records.removeAll { ids.contains($0.id) }
        guard persist() else {
            records = previous
            return 0
        }
        for record in removed {
            progress[record.id] = nil
            if record.state == .downloading, let token = record.token {
                Task { _ = await transport.cancel(token) }
            }
            deleteFiles(of: record)
        }
        return removed.count
    }

    /// Checks that saved copies still exist, for example when the list appears.
    func refresh() {
        guard ensureLoaded() else { return }
        var changed = false
        for index in records.indices where records[index].state == .completed && files.url(for: records[index]) == nil {
            records[index].state = .failed(.missingFile)
            records[index].fileName = nil
            records[index].assetPath = nil
            changed = true
        }
        if changed { persist() }
    }

    // MARK: Background launches

    func handleBackgroundEvents(identifier: String, completion: @escaping () -> Void) {
        // The session can deliver everything before UIKit hands over its completion handler.
        if finishedSessions.remove(identifier) != nil || transport.reconnect(identifier: identifier) == false {
            completion()
        } else {
            backgroundCompletions[identifier, default: []].append(completion)
        }
    }

    // MARK: Events

    func handle(_ event: DownloadEvent) async {
        switch event {
        case .progress(let token, let value): update(value, for: token)
        case .staged(let token, let url): await finish(token, at: url)
        case .assetLocation(let token, let path):
            guard let index = openIndex(of: token) else { return }
            records[index].assetPath = path
            persist()
        case .assetFinished(let token):
            guard let index = openIndex(of: token) else { return }
            if let url = files.url(for: records[index]) {
                await finish(token, at: url)
            } else {
                fail(at: index, .storage)
            }
        case .failed(let token, let failure, let resumeData):
            guard let index = openIndex(of: token) else { return }
            fail(at: index, failure)
            if let resumeData { files.saveResumeData(resumeData, for: records[index].id) }
        case .backgroundEventsFinished(let identifier):
            // Earlier events are already saved, so the system may suspend the app now.
            if let completions = backgroundCompletions.removeValue(forKey: identifier) {
                completions.forEach { $0() }
            } else {
                finishedSessions.insert(identifier)
            }
        }
    }

    /// Matches the saved list with the work the system finished, continued or lost without the app.
    func reconcile() async {
        guard isLoaded else { return }
        let expected = active.compactMap(\.token)
        let hasHLS = active.contains { $0.medium == .hls }
        let running = await transport.activeTokens(includingHLS: hasHLS)
        for token in expected where running.contains(token) == false {
            guard let index = openIndex(of: token) else { continue }
            if records[index].medium == .file, let staged = files.stagedFile(for: token) {
                await finish(token, at: staged)
            } else {
                // The token stays valid, so a completion that is still on its way is accepted.
                fail(at: index, .interrupted)
            }
        }
        let known = Set(records.compactMap(\.token))
        for token in running.subtracting(known) { _ = await transport.cancel(token) }
        files.removeOrphans(keeping: records)
    }

    // MARK: Private

    private func index(of id: UUID) -> Int? { records.firstIndex { $0.id == id } }

    /// Finds the attempt that may still accept a result.
    private func openIndex(of token: UUID) -> Int? {
        records.firstIndex {
            $0.token == token && ($0.state == .downloading || $0.state == .failed(.interrupted))
        }
    }

    private func dropWifiRule(at index: Int) {
        guard records[index].wifiOnly == true else { return }
        records[index].wifiOnly = nil
        files.removeResumeData(for: records[index].id)
    }

    /// Returns `false`, with the record as it was, when the list could not be saved.
    @discardableResult
    private func begin(at index: Int, isQuiet: Bool = false) -> Bool {
        let previous = records[index]
        let id = previous.id
        progress[id] = nil
        if records[index].medium == .hls, records[index].hasAuthorizedHLS == false {
            records[index].state = .awaitingAuthorization
            guard persist() else {
                records[index] = previous
                return false
            }
            if isQuiet == false { announce(String(localized: "Prenos čaka na tvojo potrditev med prenosi.")) }
            return true
        }
        if let available = capacity(), available < Self.reservedCapacity {
            guard fail(at: index, .insufficientSpace, isNew: true) else {
                records[index] = previous
                return false
            }
            if isQuiet == false { announce(String(localized: DownloadFailure.insufficientSpace.explanation)) }
            return true
        }
        // A partial HLS package cannot be continued by a new task.
        if previous.assetPath != nil { try? files.removeMedia(of: previous) }
        let token = UUID()
        records[index].token = token
        records[index].state = .downloading
        records[index].fileName = nil
        records[index].assetPath = nil
        records[index].byteCount = nil
        records[index].completedAt = nil
        // A transfer that is not in the saved list could not be found after a relaunch.
        guard persist() else {
            records[index] = previous
            return false
        }
        let record = records[index]
        transport.start(DownloadRequest(
            token: token, url: record.track.requestURL, title: record.track.title, medium: record.medium,
            resumeData: record.medium == .file ? files.takeResumeData(for: id) : nil,
            allowsCellular: record.wifiOnly != true, authorization: login(record.track)?.authorization
        ))
        if isQuiet == false { announce(String(localized: "Prenos se je začel.")) }
        return true
    }

    private func update(_ value: DownloadProgress, for token: UUID) {
        guard let index = openIndex(of: token) else { return }
        let id = records[index].id
        // The size is known only after the server answers, so space is checked with the first report.
        if progress[id] == nil, let expected = value.expected, let available = capacity(),
           expected - (value.received ?? 0) + Self.reservedCapacity > available {
            fail(at: index, .insufficientSpace)
            Task { _ = await transport.cancel(token) }
            return
        }
        if records[index].state != .downloading {
            records[index].state = .downloading
            persist()
        }
        progress[id] = value
    }

    private func finish(_ token: UUID, at url: URL) async {
        guard let medium = openIndex(of: token).map({ records[$0].medium }) else {
            // A repeated report must not delete the file of a completed download.
            if records.contains(where: { $0.token == token }) == false { files.removeStagedFile(for: token) }
            return
        }
        let result = await validate(url, medium)
        guard let index = openIndex(of: token) else {
            if records.contains(where: { $0.token == token }) == false { files.removeStagedFile(for: token) }
            return
        }
        let id = records[index].id
        switch result {
        case .playable(let byteCount):
            records[index].state = .completed
            records[index].byteCount = byteCount
            records[index].completedAt = .now
            if medium == .file { records[index].fileName = url.lastPathComponent }
            progress[id] = nil
            files.removeResumeData(for: id)
            persist()
            report(records[index])
        case .hlsPlaylist:
            files.removeStagedFile(for: token)
            records[index].medium = .hls
            records[index].state = .awaitingAuthorization
            records[index].token = nil
            progress[id] = nil
            persist()
        case .invalid:
            fail(at: index, .invalidMedia)
        }
    }

    @discardableResult
    private func fail(at index: Int, _ failure: DownloadFailure, isNew: Bool = false) -> Bool {
        // Only an interrupted attempt can still produce a result worth keeping.
        if failure != .interrupted {
            try? files.removeMedia(of: records[index])
            records[index].token = nil
            records[index].assetPath = nil
        }
        records[index].state = .failed(failure)
        progress[records[index].id] = nil
        let isSaved = persist()
        // A start that could not be saved is taken back, so there is nothing to report.
        if isSaved || !isNew { report(records[index]) }
        return isSaved
    }

    private func deleteFiles(of record: DownloadRecord) {
        do {
            try files.removeMedia(of: record)
        } catch {
            show("Prenos je odstranjen s seznama, datoteke pa ni bilo mogoče izbrisati.")
        }
    }

    private func load() {
        switch files.load() {
        case .records(let saved):
            records = saved
            isLoaded = true
        case .setAside:
            isLoaded = true
            message = String(localized: "Seznama prenosov ni bilo mogoče prebrati. Stare datoteke so ohranjene, seznam pa je prazen.")
        case .unreadable:
            isLoaded = false
        }
    }

    /// The list is protected until the first unlock after a restart, so reading is repeated later.
    private func ensureLoaded() -> Bool {
        if loadQuietly() { return true }
        show("Seznam prenosov trenutno ni dostopen. Poskusi znova.")
        return false
    }

    private func loadQuietly() -> Bool {
        if isLoaded { return true }
        load()
        guard isLoaded else { return false }
        Task { await reconcile() }
        return true
    }

    @discardableResult
    private func persist() -> Bool {
        do {
            try files.save(records)
            return true
        } catch {
            show("Seznama prenosov ni bilo mogoče shraniti. Preveri prostor na napravi.")
            return false
        }
    }

    private func show(_ text: LocalizedStringResource) {
        let text = String(localized: text)
        message = text
        announce(text)
    }
}
