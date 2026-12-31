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
    /// What the listener wanted before the sign-in.
    @ObservationIgnored private var afterSignIn: (@MainActor () -> Void)?

    private(set) var saved: [VaultSavedTitle] = []
    private(set) var jobs: [VaultTitle.ID: VaultJob] = [:]
    private(set) var recentDownloads = 0
    var episodes: [VaultTitle.ID: VaultEpisodes] = [:]
    @ObservationIgnored private var requestStarts: [UUID: Date] = [:]
    /// When an old list was last replaced or could not be.
    @ObservationIgnored var episodeUpdates: [VaultTitle.ID: Date] = [:]
    @ObservationIgnored var spools: [VaultPart: WeakSpool] = [:]
    @ObservationIgnored var episodeTasks: [VaultTitle.ID: Task<Void, Never>] = [:]

    @ObservationIgnored private var queue: [VaultTitle] = []
    @ObservationIgnored private var running: (title: VaultTitle, task: Task<Void, Never>)?
    /// The running download should keep its part after it is stopped.
    @ObservationIgnored private var isPausing = false
    @ObservationIgnored private var background: ContinuedWork?
    @ObservationIgnored private var ledger: VaultDownloadLedger
    @ObservationIgnored private var loaded: Request?
    @ObservationIgnored private var nextPage: URL?
    /// The listener signed out, or the password was refused. Only a new sign-in changes that.
    @ObservationIgnored private var isSignedOut = false
    @ObservationIgnored private var preparation: Task<Void, Never>?

    let client: VaultClient
    private let store: any VaultCredentialStoring
    let files: VaultFiles
    let cache: VaultCache
    private let resumes: VaultResumeStore
    private let defaults: UserDefaults
    let announce: @MainActor (String) -> Void

    init(
        client: VaultClient = VaultClient(),
        store: any VaultCredentialStoring = VaultCredentialStore(),
        files: VaultFiles = VaultFiles(),
        resumes: VaultResumeStore = VaultResumeStore(),
        cache: VaultCache = VaultCache(),
        defaults: UserDefaults = .standard,
        announce: @escaping @MainActor (String) -> Void = VaultAnnouncement.post
    ) {
        self.client = client
        self.store = store
        self.files = files
        self.resumes = resumes
        self.cache = cache
        self.defaults = defaults
        self.announce = announce
        ledger = .load(from: defaults)
    }

    var request: Request { Request(category: category, query: query) }

    func prepare() async {
        if let preparation {
            await preparation.value
            // The Keychain is closed until the first unlock, for example after a start from the lock screen.
            if email == nil, isSignedOut == false { await loadLogin() }
            return
        }
        let task = Task { await load() }
        preparation = task
        await task.value
    }

    private func load() async {
        files.removePartial()
        cache.removePartial()
        saved = files.savedTitles()
        for entry in resumes.entries() where jobs[entry.title.id] == nil && savedTitle(for: entry.title) == nil {
            jobs[entry.title.id] = VaultJob(title: entry.title, phase: .paused(received: entry.received, expected: entry.expected))
        }
        recentDownloads = ledger.count()
        await loadLogin()
    }

    private func loadLogin() async {
        guard let credentials = store.load() else { return }
        email = credentials.email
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
        // Lists that only waited for the right password open again.
        for (id, state) in episodes where state == .failed(.loginFailed) || state == .failed(.loginRequired) { episodes[id] = nil }
        self.email = credentials.email
        isSignedOut = false
        // The session already works, so a Keychain failure only affects the next launch.
        do {
            if remember { try store.save(credentials) } else { try store.delete() }
        } catch {
            announce(VaultError.from(error).localizedDescription)
        }
        isSigningIn = false
        let wanted = afterSignIn
        afterSignIn = nil
        wanted?()
    }

    func signInDismissed() {
        afterSignIn = nil
    }

    /// Asks for the account and then goes on with what the listener wanted.
    func requestSignIn(then action: @escaping @MainActor () -> Void = {}) {
        afterSignIn = action
        isSigningIn = true
    }

    func signOut() async throws {
        try store.delete()
        isSignedOut = true
        queue = []
        jobs = jobs.filter { $0.key == running?.title.id }
        resumes.removeAll()
        isPausing = false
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
        if let job = jobs[title.id], job.isStopped == false { return }
        guard email != nil else {
            requestSignIn { [weak self] in self?.download(title) }
            return
        }
        jobs[title.id] = VaultJob(title: title)
        queue.append(title)
        startNext()
    }

    /// Keeps the part that is already here.
    func pause(_ title: VaultTitle) {
        guard running?.title.id == title.id, case .downloading = jobs[title.id]?.phase else { return }
        isPausing = true
        running?.task.cancel()
    }

    func cancel(_ title: VaultTitle) {
        resumes.remove(title)
        if running?.title.id == title.id {
            isPausing = false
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
        guard running == nil else { return }
        guard queue.isEmpty == false else {
            background?.end()
            background = nil
            return
        }
        let title = queue.removeFirst()
        isPausing = false
        if background == nil {
            background = ContinuedWork(title: String(localized: "Prenos iz AudioVaulta"), subtitle: title.name) { [weak self] in
                self?.backgroundExpired()
            }
        }
        background?.report(0, subtitle: title.name)
        running = (title, Task {
            await run(title)
            running = nil
            startNext()
        })
    }

    /// The system takes the time in the background away. Unpacking simply waits until the app is opened again.
    private func backgroundExpired() {
        background = nil
        for title in queue { jobs[title.id]?.phase = .paused(received: 0, expected: 0) }
        queue = []
        if let title = running?.title { pause(title) }
    }

    private func run(_ title: VaultTitle) async {
        let resume = resumes.entry(for: title)
        do {
            update(title, .downloading(received: resume?.received ?? 0, expected: resume?.expected ?? 0))
            let payload = try await client.download(title, resuming: resume?.data) { [weak self] event in
                try await self?.meter(event)
            } progress: { [weak self] received, expected in
                Task { @MainActor in self?.update(title, .downloading(received: received, expected: expected)) }
            }
            resumes.remove(title)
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
        var amount: (received: Int64, expected: Int64) = (0, 0)
        if case .downloading(let received, let expected) = jobs[title.id]?.phase { amount = (received, expected) }
        let isStopped = VaultError.isCancellation(error) || Task.isCancelled
        if let interruption = error as? VaultInterruption, isStopped == false || isPausing {
            try? resumes.save(.init(title: title, data: interruption.resumeData, received: amount.received, expected: amount.expected))
        } else {
            resumes.remove(title)
            amount = (0, 0)
        }
        guard isStopped == false else {
            jobs[title.id]?.phase = .paused(received: amount.received, expected: amount.expected)
            if isPausing { announce(String(localized: "Prenos je začasno ustavljen: \(title.name)")) } else { jobs[title.id] = nil }
            return
        }
        let failure = VaultError.from(error)
        jobs[title.id]?.phase = .failed(failure)
        announce(String(localized: "Prenos ni uspel: \(title.name). \(failure.localizedDescription)"))
        forgetLogin(after: failure)
    }

    /// A remembered password that no longer works is not used again. The next attempt asks for a new one.
    func forgetLogin(after failure: VaultError) {
        guard failure == .loginFailed || failure == .loginRequired else { return }
        email = nil
        guard failure == .loginFailed else { return }
        try? store.delete()
        isSignedOut = true
        Task { await client.use(nil) }
    }

    /// Older requests leave the count by themselves.
    func updateCount() {
        let count = ledger.count()
        if recentDownloads != count { recentDownloads = count }
    }

    func meter(_ event: VaultMeterEvent) throws {
        defer { recentDownloads = ledger.count() }
        switch event {
        case .sending(let id): requestStarts[id] = try ledger.record()
        case .returned(let id): if let start = requestStarts.removeValue(forKey: id) { ledger.giveBack(start) }
        }
        ledger.save(to: defaults)
    }

    /// Progress arrives from other threads and may be late, so it never moves a download backwards.
    private func update(_ title: VaultTitle, _ phase: VaultJob.Phase) {
        guard let job = jobs[title.id] else { return }
        switch (job.phase, phase) {
        case (.failed, _), (.paused, _), (.unpacking, .downloading):
            return
        case (.downloading(let old, _), .downloading(let new, _)) where new < old:
            return
        case (.unpacking(let old), .unpacking(let new)) where new < old:
            return
        default:
            jobs[title.id]?.phase = phase
        }
        switch phase {
        case .downloading(let received, let expected) where expected > 0: background?.report(Double(received) / Double(expected) * 0.9)
        case .unpacking(let fraction): background?.report(0.9 + fraction * 0.1)
        default: break
        }
    }
}
