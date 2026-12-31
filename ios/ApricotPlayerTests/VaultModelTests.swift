import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
struct VaultModelTests {
    let transport = VaultFakeTransport()
    let store = VaultFakeStore(VaultSample.credentials)
    let folder: VaultTestFolder
    let defaults: UserDefaults
    let model: VaultModel

    init() throws {
        folder = try VaultTestFolder()
        // A suite name that is a path keeps its file in the test folder.
        defaults = try #require(UserDefaults(suiteName: folder.url.appending(path: "defaults").path))
        transport.acceptLogin()
        transport.reply("GET", "/", .init(body: Data(VaultSample.homePage.utf8)))
        transport.reply("GET", "/download/101", .init(type: "audio/mpeg", body: Data("sound".utf8)))
        model = VaultModel(client: VaultClient(transport: transport), store: store, files: folder.files, defaults: defaults, announce: { _ in })
    }

    private func finishDownloads() async throws {
        while model.jobs.values.contains(where: { $0.isStopped == false }) {
            try await Task.sleep(for: .milliseconds(5))
        }
    }

    @Test(.timeLimit(.minutes(1)))
    func downloadsTitleForListening() async throws {
        await model.prepare()
        model.download(VaultSample.movie)
        model.download(VaultSample.movie)
        try await finishDownloads()
        let saved = try #require(model.savedTitle(for: VaultSample.movie))
        #expect(model.tracks(of: saved).map(\.kind) == [.audioVault])
        #expect(model.recentDownloads == 1)
        #expect(transport.requests(to: "/download/101") == 1)
    }

    @Test(.timeLimit(.minutes(1)))
    func continuesDownloadAfterSignIn() async throws {
        store.delete()
        await model.prepare()
        model.download(VaultSample.movie)
        #expect(model.isSigningIn)
        #expect(model.jobs.isEmpty)
        try await model.signIn(email: " a+b@example.com ", password: VaultSample.credentials.password, remember: true)
        #expect(model.isSigningIn == false)
        #expect(store.load() == VaultSample.credentials)
        try await finishDownloads()
        #expect(model.savedTitle(for: VaultSample.movie) != nil)
    }

    @Test func doesNotStoreLoginWithoutConsent() async throws {
        store.delete()
        try await model.signIn(email: "a@example.com", password: "x", remember: false)
        #expect(store.load() == nil)
        #expect(model.email == "a@example.com")
    }

    @Test(.timeLimit(.minutes(1)))
    func forgetsRefusedPassword() async throws {
        transport.reply("POST", "/login", .init(url: "https://direct.audiovault.net/login"))
        await model.prepare()
        model.download(VaultSample.movie)
        try await finishDownloads()
        #expect(model.jobs[VaultSample.movie.id]?.phase == .failed(.loginFailed))
        #expect(store.load() == nil)
        #expect(model.email == nil)
    }

    @Test(.timeLimit(.minutes(1)))
    func keepsLoginWhenOffline() async throws {
        transport.reply("GET", "/login")
        await model.prepare()
        model.download(VaultSample.movie)
        try await finishDownloads()
        #expect(model.jobs[VaultSample.movie.id]?.phase == .failed(.offline))
        #expect(store.load() == VaultSample.credentials)
    }

    @Test(.timeLimit(.minutes(1)))
    func stopsAtDailyLimit() async throws {
        var ledger = VaultDownloadLedger()
        for _ in 0..<VaultLimits.downloadsPerDay { try ledger.record() }
        ledger.save(to: defaults)
        let model = VaultModel(client: VaultClient(transport: transport), store: store, files: folder.files, defaults: defaults, announce: { _ in })
        await model.prepare()
        model.download(VaultSample.movie)
        while model.jobs[VaultSample.movie.id]?.isStopped == false { try await Task.sleep(for: .milliseconds(5)) }
        #expect(model.jobs[VaultSample.movie.id]?.phase == .failed(.dailyLimit))
        #expect(transport.requests(to: "/download/101") == 0)
    }

    @Test func limitCoversLastDayOnly() throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        var ledger = VaultDownloadLedger()
        for _ in 0..<VaultLimits.downloadsPerDay { try ledger.record(at: now) }
        #expect(throws: VaultError.dailyLimit) { try ledger.record(at: now.addingTimeInterval(86_000)) }
        try ledger.record(at: now.addingTimeInterval(86_401))
        #expect(ledger.count(at: now.addingTimeInterval(86_401)) == 1)
    }

    @Test func returningKeepsCatalog() async {
        await model.loadCatalog()
        await model.loadCatalog()
        #expect(model.titles == [VaultSample.movie])
        #expect(transport.requests(to: "/") == 1)
        model.category = .shows
        await model.loadCatalog()
        #expect(model.titles == [VaultSample.show])
    }

    @Test func clearingSearchReturnsToRecent() {
        model.searchText = " star "
        #expect(model.request.query.isEmpty)
        model.submitSearch()
        #expect(model.request.query == "star")
        model.searchText = ""
        #expect(model.request.query.isEmpty)
    }

    @Test func signingOutForgetsAccount() async throws {
        await model.prepare()
        try await model.signOut()
        #expect(store.load() == nil)
        #expect(model.email == nil)
    }
}
