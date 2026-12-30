import Foundation
import Observation

@MainActor @Observable
final class VaultModel {
    /// What the catalog section shows. A change starts a new load and cancels the previous one.
    struct Request: Hashable {
        var category: VaultCategory
        var query: String
    }

    /// Shared, so a download survives leaving the screen.
    static let shared = VaultModel()

    var category = VaultCategory.movies
    var searchText = "" {
        didSet { if searchText.isEmpty { query = "" } }
    }
    private(set) var query = ""

    private(set) var titles: [VaultTitle] = []
    private(set) var isLoading = false
    private(set) var catalogError: VaultError?
    private(set) var hasMore = false

    private(set) var email: String?
    var isSigningIn = false
    /// The title whose download continues after a successful sign-in.
    private var titleAfterSignIn: VaultTitle?

    private(set) var saved: [VaultSavedTitle] = []
    private(set) var jobs: [VaultTitle.ID: VaultJob] = [:]
    private(set) var recentDownloads = 0

    @ObservationIgnored private var queue: [VaultTitle] = []
    @ObservationIgnored private var running: (title: VaultTitle, task: Task<Void, Never>)?
    @ObservationIgnored private var ledger: VaultDownloadLedger
    @ObservationIgnored private var loaded: Request?
    @ObservationIgnored private var nextPage: URL?
    @ObservationIgnored private var isPrepared = false

    private let client: VaultClient
    private let store: any VaultCredentialStoring
    private let files: VaultFiles
    private let defaults: UserDefaults
    private let announce: @MainActor (String) -> Void

    init(
        client: VaultClient = VaultClient(),
        store: any VaultCredentialStoring = VaultCredentialStore(),
        files: VaultFiles = VaultFiles(),
        defaults: UserDefaults = .standard,
        announce: @escaping @MainActor (String) -> Void = VaultAnnouncement.post
    ) {
        self.client = client
        self.store = store
        self.files = files
        self.defaults = defaults
        self.announce = announce
        ledger = .load(from: defaults)
    }

    var request: Request { Request(category: category, query: query) }

    func prepare() async {
        guard isPrepared == false else { return }
        isPrepared = true
        files.removePartial()
        saved = files.savedTitles()
        recentDownloads = ledger.count()
        let credentials = store.load()
        email = credentials?.email
        await client.use(credentials)
    }

    // MARK: Catalog

    func submitSearch() {
        query = searchText.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Loads the present request. Coming back to the screen keeps the list, so VoiceOver focus stays in place.
    func loadCatalog(force: Bool = false) async {
        let request = request
        guard force || loaded != request else { return }
        if loaded != request { titles = [] }
        loaded = nil
        nextPage = nil
        hasMore = false
        catalogError = nil
        isLoading = true
        do {
            let catalog = if request.query.isEmpty {
                try await client.recent(request.category)
            } else {
                try await client.search(request.query, in: request.category)
            }
            guard Task.isCancelled == false, request == self.request else { return }
            titles = catalog.titles
            nextPage = catalog.nextPage
            hasMore = catalog.nextPage != nil
            loaded = request
            isLoading = false
            if request.query.isEmpty == false {
                announce(String(localized: "Število prikazanih zadetkov: \(titles.count)"))
            }
        } catch {
            // A newer request already owns the loading state.
            guard request == self.request else { return }
            isLoading = false
            guard VaultError.isCancellation(error) == false else { return }
            catalogError = .from(error)
        }
    }

    func loadMore() async {
        guard let nextPage, isLoading == false, let request = loaded else { return }
        isLoading = true
        catalogError = nil
        do {
            let catalog = try await client.catalog(at: nextPage, category: request.category)
            guard loaded == request, request == self.request else { return }
            let known = Set(titles.map(\.id))
            let added = catalog.titles.filter { known.contains($0.id) == false }
            titles += added
            self.nextPage = catalog.nextPage
            hasMore = catalog.nextPage != nil
            isLoading = false
            announce(String(localized: "Dodani zadetki: \(added.count)"))
        } catch {
            guard loaded == request, request == self.request else { return }
            isLoading = false
            if VaultError.isCancellation(error) == false { catalogError = .from(error) }
        }
    }

    // MARK: Account

    func signIn(email: String, password: String, remember: Bool) async throws {
        let credentials = VaultCredentials(
            email: email.trimmingCharacters(in: .whitespacesAndNewlines),
            password: password
        )
        do {
            try await client.signIn(credentials)
        } catch {
            if VaultError.isCancellation(error) { throw CancellationError() }
            throw VaultError.from(error)
        }
        self.email = credentials.email
        // The session already works, so a Keychain failure only affects the next launch.
        do {
            if remember { try store.save(credentials) } else { try store.delete() }
        } catch {
            announce(VaultError.from(error).localizedDescription)
        }
        isSigningIn = false
        if let title = titleAfterSignIn {
            titleAfterSignIn = nil
            download(title)
        }
    }

    func signInDismissed() {
        titleAfterSignIn = nil
    }

    func signOut() async throws {
        try store.delete()
        queue.forEach { jobs[$0.id] = nil }
        queue = []
        running?.task.cancel()
        email = nil
        await client.signOut()
    }

    // MARK: Downloads

    func savedTitle(for title: VaultTitle) -> VaultSavedTitle? {
        saved.first { $0.id == title.id }
    }

    func tracks(of saved: VaultSavedTitle) -> [Track] {
        files.tracks(of: saved)
    }

    func download(_ title: VaultTitle) {
        guard savedTitle(for: title) == nil else { return }
        if let job = jobs[title.id], job.isFailed == false { return }
        guard email != nil else {
            titleAfterSignIn = title
            isSigningIn = true
            return
        }
        jobs[title.id] = VaultJob(title: title)
        queue.append(title)
        startNext()
    }

    func cancel(_ title: VaultTitle) {
        if running?.title.id == title.id {
            running?.task.cancel()
        } else {
            queue.removeAll { $0.id == title.id }
            jobs[title.id] = nil
        }
    }

    func delete(_ title: VaultTitle) throws {
        try files.delete(title)
        saved = files.savedTitles()
    }

    /// AudioVault asks for one connection, so only one download runs at a time.
    private func startNext() {
        guard running == nil, queue.isEmpty == false else { return }
        let title = queue.removeFirst()
        running = (title, Task {
            await run(title)
            running = nil
            startNext()
        })
    }

    private func run(_ title: VaultTitle) async {
        do {
            update(title, .downloading(received: 0, expected: 0))
            let payload = try await client.download(title) { [weak self] in
                try await self?.countDownload()
            } progress: { [weak self] received, expected in
                Task { @MainActor in self?.update(title, .downloading(received: received, expected: expected)) }
            }
            update(title, .unpacking(0))
            _ = try await files.install(payload, as: title) { [weak self] fraction in
                Task { @MainActor in self?.update(title, .unpacking(fraction)) }
            }
            jobs[title.id] = nil
            saved = files.savedTitles()
            announce(String(localized: "Pripravljeno za poslušanje: \(title.name)"))
        } catch {
            finish(title, with: error)
        }
    }

    private func finish(_ title: VaultTitle, with error: any Error) {
        guard VaultError.isCancellation(error) == false, Task.isCancelled == false else {
            jobs[title.id] = nil
            return
        }
        let failure = VaultError.from(error)
        jobs[title.id]?.phase = .failed(failure)
        announce(String(localized: "Prenos ni uspel: \(title.name). \(failure.localizedDescription)"))
        if failure == .loginFailed || failure == .loginRequired {
            // The remembered password no longer works. The next attempt asks for a new one.
            try? store.delete()
            email = nil
        }
    }

    private func countDownload() throws {
        defer { recentDownloads = ledger.count() }
        try ledger.record()
        ledger.save(to: defaults)
    }

    /// Progress arrives from other threads and may be late, so it never moves a download backwards.
    private func update(_ title: VaultTitle, _ phase: VaultJob.Phase) {
        guard let job = jobs[title.id] else { return }
        switch (job.phase, phase) {
        case (.failed, _), (.unpacking, .downloading):
            return
        case (.downloading(let old, _), .downloading(let new, _)) where new < old:
            return
        case (.unpacking(let old), .unpacking(let new)) where new < old:
            return
        default:
            jobs[title.id]?.phase = phase
        }
    }
}
