import Accessibility
import Foundation
import Observation

/// Keeps offline copies of tracks. Transfers continue in the system process while the app is suspended.
@MainActor
@Observable
final class Downloads {
    static let shared = Downloads()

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
    @ObservationIgnored private var isLoaded = false
    @ObservationIgnored private var backgroundCompletions: [String: [() -> Void]] = [:]
    @ObservationIgnored private var finishedSessions: Set<String> = []

    convenience init() {
        let files = DownloadFiles(root: .applicationSupportDirectory.appending(path: "Offline", directoryHint: .isDirectory))
        self.init(
            files: files, transport: URLSessionDownloadTransport(files: files),
            capacity: { files.availableCapacity() }, validate: DownloadValidator.validate,
            announce: { AccessibilityNotification.Announcement($0).post() }
        )
    }

    init(
        files: DownloadFiles, transport: any DownloadTransport,
        capacity: @escaping @MainActor () -> Int64?,
        validate: @escaping @Sendable (URL, DownloadMedium) async -> DownloadValidation,
        announce: @escaping @MainActor (String) -> Void
    ) {
        self.files = files
        self.transport = transport
        self.capacity = capacity
        self.validate = validate
        self.announce = announce
        load()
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
            report(error.explanation)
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
            begin(at: index)
        }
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

    func removeCompleted() {
        guard ensureLoaded() else { return }
        let removed = completed
        let previous = records
        records.removeAll { $0.state == .completed }
        guard persist() else {
            records = previous
            return
        }
        removed.forEach(deleteFiles)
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

    private func begin(at index: Int) {
        let id = records[index].id
        progress[id] = nil
        if records[index].medium == .hls, records[index].hasAuthorizedHLS == false {
            records[index].state = .awaitingAuthorization
            if persist() { announce(String(localized: "Prenos čaka na tvojo potrditev med prenosi.")) }
            return
        }
        if let available = capacity(), available < Self.reservedCapacity {
            fail(at: index, .insufficientSpace)
            announce(String(localized: DownloadFailure.insufficientSpace.explanation))
            return
        }
        let previous = records[index]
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
            return
        }
        let record = records[index]
        transport.start(DownloadRequest(
            token: token, url: record.track.requestURL, title: record.track.title, medium: record.medium,
            resumeData: record.medium == .file ? files.takeResumeData(for: id) : nil
        ))
        announce(String(localized: "Prenos se je začel."))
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

    private func fail(at index: Int, _ failure: DownloadFailure) {
        // Only an interrupted attempt can still produce a result worth keeping.
        if failure != .interrupted {
            try? files.removeMedia(of: records[index])
            records[index].token = nil
            records[index].assetPath = nil
        }
        records[index].state = .failed(failure)
        progress[records[index].id] = nil
        persist()
    }

    private func deleteFiles(of record: DownloadRecord) {
        do {
            try files.removeMedia(of: record)
        } catch {
            report("Prenos je odstranjen s seznama, datoteke pa ni bilo mogoče izbrisati.")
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
        if isLoaded { return true }
        load()
        guard isLoaded else {
            report("Seznam prenosov trenutno ni dostopen. Poskusi znova.")
            return false
        }
        Task { await reconcile() }
        return true
    }

    @discardableResult
    private func persist() -> Bool {
        do {
            try files.save(records)
            return true
        } catch {
            report("Seznama prenosov ni bilo mogoče shraniti. Preveri prostor na napravi.")
            return false
        }
    }

    private func report(_ text: LocalizedStringResource) {
        let text = String(localized: text)
        message = text
        announce(text)
    }
}
