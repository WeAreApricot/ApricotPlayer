import Foundation
import Observation

/// Google Drive sync of the whole app. One pass runs at a time. Background
/// passes are silent: they never speak, open anything or move focus.
@MainActor
@Observable
final class DriveSyncModel {
    enum Trigger { case opened, closed, stopped }

    /// The open step of connecting. All steps share one sheet.
    enum Step: Equatable {
        case secret(DriveCloud)
        /// The password no longer opens the data.
        case unlock
        case merge
        /// A new recovery key to keep, or nil while another device has to approve this one.
        case finished(key: String?)
    }

    let configuration: DriveConfiguration?
    private(set) var isSignedIn = false
    private(set) var status: DriveStatus?
    private(set) var isWorking = false
    /// The last problem. It stays readable until the next success.
    private(set) var failure: DriveError?
    private(set) var firstMerge: DriveFirstMerge?
    /// An error to show inside the open step.
    private(set) var stepError: String?
    var step: Step?
    var notice: SyncNotice?

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let player: Player
    @ObservationIgnored private let account: GoogleAccount?
    @ObservationIgnored private let engine: DriveSyncEngine?
    @ObservationIgnored private let settling: Duration
    @ObservationIgnored private var running: Task<Void, Never>?
    @ObservationIgnored private var scheduled: Task<Void, Never>?
    @ObservationIgnored private var observation: Task<Void, Never>?
    /// Something happened during a pass and needs another one.
    @ObservationIgnored private var isStale = false

    init(
        library: Library, player: Player, configuration: DriveConfiguration? = .current, store: DriveStore = DriveStore(),
        http: DriveHTTP = .live, secrets: any SecretStore = KeychainSecretStore(service: "ApricotPlayer.Drive"),
        settling: Duration = .seconds(5)
    ) {
        self.library = library
        self.player = player
        self.configuration = configuration
        self.settling = settling
        if let configuration {
            let account = GoogleAccount(configuration: configuration, http: http, secrets: secrets)
            self.account = account
            engine = DriveSyncEngine(
                store: store, drive: GoogleDrive(http: http) { try await account.token(replacing: $0) }, secrets: secrets
            )
        } else {
            account = nil
            engine = nil
        }
    }

    var isAvailable: Bool { engine != nil }
    var isConnected: Bool { status != nil }

    /// One line for the row that opens Google Drive sync.
    var summary: String {
        guard let status else { return String(localized: "Ni povezano") }
        if isWorking { return String(localized: "Sinhronizacija poteka") }
        if failure?.needsUser == true { return String(localized: "Potrebuje tvojo pozornost") }
        if status.isPending { return String(localized: "Čaka na odobritev") }
        if status.needsFirstMerge { return String(localized: "Prva združitev še ni potrjena") }
        if !status.state.conflicts.isEmpty {
            return String(localized: "Čaka na odločitev: \(status.state.conflicts.count)")
        }
        return status.isAutomatic ? String(localized: "Povezano") : String(localized: "Samodejna sinhronizacija je izklopljena")
    }

    // MARK: Automatic sync

    func start() async {
        guard engine != nil, observation == nil else { return }
        observation = Task { [weak self, player] in
            var wasPlaying = false
            for await isPlaying in Observations({ player.isPlaying }) {
                if wasPlaying, !isPlaying { self?.trigger(.stopped) }
                wasPlaying = isPlaying
            }
        }
        await refresh()
    }

    func trigger(_ trigger: Trigger) {
        guard let status, status.isAutomatic, !status.needsFirstMerge, step == nil, failure?.needsUser != true else { return }
        // A running pass finishes first. Another one then takes the new changes.
        guard !isWorking else { isStale = true; return }
        scheduled?.cancel()
        let delay: Duration = trigger == .closed ? .zero : settling
        let task = Task {
            do { try await Task.sleep(for: delay) } catch { return }
            // The next track started, so this was not the end of listening.
            guard !Task.isCancelled, self.status?.isAutomatic == true else { return }
            if trigger == .stopped, player.isPlaying { return }
            guard !isWorking else { isStale = true; return }
            await run { _ = try await self.pass(.sync) }
        }
        scheduled = task
        Task { await BackgroundWork.run(task) }
    }

    // MARK: Commands

    func refresh() async {
        guard let engine, let account else { return }
        do {
            isSignedIn = try await account.isSignedIn()
            status = try await engine.status()
        } catch { failure = error as? DriveError ?? .local }
    }

    func authorization() -> GoogleAuthorization? { configuration.map(GoogleAuthorization.init) }

    /// The answer of Google's page. Continues with the first step of connecting.
    func signedIn(_ authorization: GoogleAuthorization, callback: URL) async {
        await command { engine, account in
            try await account.finish(authorization, callback: callback)
            self.isSignedIn = true
            if self.status == nil {
                self.step = .secret(try await engine.inspect())
            } else if self.status?.needsFirstMerge == true {
                // Approved or not, the user sees the changes before the first merge.
                try await self.prepareFirst()
            } else {
                _ = try await self.pass(.sync)
                self.library.announce(String(localized: "Prijava je uspela. Sinhronizacija je končana."))
            }
        }
    }

    func signInFailed(_ error: any Error) {
        show(error as? DriveError ?? .denied)
    }

    /// Continues connecting with the existing sign-in.
    func beginSetup() async {
        await command { engine, _ in self.step = .secret(try await engine.inspect()) }
    }

    func connect(_ setup: DriveSetup, to cloud: DriveCloud) async {
        await stepCommand { engine in
            try await engine.connect(setup, to: cloud)
            try await self.prepareFirst()
        }
    }

    func unlock(_ secret: String) async {
        await stepCommand { engine in
            try await engine.unlock(secret)
            if self.status?.needsFirstMerge == true {
                try await self.prepareFirst()
            } else {
                _ = try await self.pass(.sync)
                self.step = nil
                self.library.announce(String(localized: "Sinhronizacija je končana."))
            }
        }
    }

    func confirmFirstMerge() async {
        await stepCommand { engine in
            do {
                try await engine.confirmFirst(try await self.phone(), current: self.player.current)
            } catch DriveError.changed {
                // The user has to agree to the new preview, too.
                try await self.prepareFirst()
                guard self.step == .merge else { return }
                throw DriveError.changed
            }
            let changes = try await self.adopt()
            self.firstMerge = nil
            if let key = try await engine.recoveryKey() {
                self.step = .finished(key: key)
            } else {
                self.step = nil
            }
            self.library.announce(String(localized: "iPhone je povezan. Spremembe na iPhonu: \(changes)."))
        }
    }

    /// Closing the sheet early leaves nothing half connected.
    func stepsClosed() async {
        stepError = nil
        guard let engine else { return }
        await engine.discardFirst()
        firstMerge = nil
        if let status, status.needsFirstMerge, !status.isPending { try? await engine.disconnect() }
        await refresh()
    }

    func syncNow() async {
        scheduled?.cancel()
        await command { _, _ in
            if self.status?.needsFirstMerge == true {
                try await self.prepareFirst()
            } else {
                let changes = try await self.pass(.sync)
                self.library.announce(
                    self.status?.state.conflicts.isEmpty == false
                        ? String(localized: "Sinhronizacija je končana. Nekatere spremembe čakajo na tvojo odločitev.")
                        : String(localized: "Sinhronizacija je končana. Spremembe na iPhonu: \(changes).")
                )
            }
        }
    }

    func cancel() {
        scheduled?.cancel()
        running?.cancel()
    }

    /// - Returns: whether the decision was saved in Google Drive.
    func resolve(_ conflict: DriveConflict, _ choice: DriveConflict.Choice) async -> Bool {
        guard let index = status?.state.conflicts.firstIndex(where: { $0.id == conflict.id }) else { return false }
        return await command { _, _ in
            _ = try await self.pass(.resolve(index: index, key: conflict.key, choice))
            self.library.announce(String(localized: "Odločitev je shranjena."))
        }
    }

    func approve(_ id: String, name: String) async {
        await command { _, _ in
            _ = try await self.pass(.approve(device: id))
            // The focus moves to the device at the same time and must not cut this off.
            Announcer.post(String(localized: "Naprava \(name) je odobrena."), isUrgent: true)
        }
    }

    func rename(_ name: String) async {
        await command { engine, _ in try await engine.rename(name) }
    }

    func setCategory(_ category: SyncCategory, isOn: Bool) async {
        guard var categories = status?.state.categories else { return }
        if isOn { categories.insert(category) } else { categories.remove(category) }
        await command { engine, _ in try await engine.setCategories(categories) }
        trigger(.opened)
    }

    func setAutomatic(_ isAutomatic: Bool) async {
        if !isAutomatic { scheduled?.cancel() }
        await command { engine, _ in try await engine.setAutomatic(isAutomatic) }
    }

    /// Check the persisted setting before replacing the library. A scheduled
    /// pass must never upload a restored snapshot without another decision.
    func pauseForRestore() async throws -> Bool {
        guard let engine else { return false }
        guard !isWorking, step == nil else { throw DriveError.concurrent }
        scheduled?.cancel()
        isWorking = true
        defer { isWorking = false }
        status = try await engine.status()
        guard status != nil else { return false }
        player.savePosition()
        do {
            try await engine.capture(try await phone(), beforeRestore: true)
        } catch {
            // The restore goes on: it can be the way out of unreadable data, and the restore point keeps the phone as it is.
            ErrorLog.shared.record(.backup, error)
        }
        // Also with automatic sync off: the user can start the next one.
        let wasAutomatic = try await engine.pauseForRestore()
        status?.isAutomatic = false
        isStale = false
        return wasAutomatic
    }

    func recoveryKey() async -> String? { try? await engine?.recoveryKey() }

    func undo() async {
        await command { engine, _ in
            try self.library.saveNow()
            let old = self.library.positions
            try await engine.undo().write(to: self.library)
            self.player.adoptSyncedPosition(replacing: old)
            self.notice = SyncNotice(
                title: String(localized: "Zadnja sinhronizacija je razveljavljena"),
                message: String(localized: "Obnovljen je iPhone. Samodejna sinhronizacija je izklopljena, ker bi naslednja sinhronizacija spremembe z drugih naprav znova prinesla.")
            )
        }
    }

    func disconnect() async {
        await command { engine, account in
            try await engine.disconnect()
            try await account.signOut()
            self.failure = nil
            self.library.announce(String(localized: "Povezava z Google Drive je prekinjena."))
        }
    }

    // MARK: One pass

    /// - Returns: the number of changes on the phone.
    private func pass(_ job: DriveBridge.Job) async throws -> Int {
        guard let engine else { return 0 }
        try await engine.capture(try await phone())
        _ = try await engine.pass(job)
        return try await adopt()
    }

    private func prepareFirst() async throws {
        guard let engine else { return }
        let phone = try await phone()
        try await engine.capture(phone)
        status = try await engine.status()
        firstMerge = try await engine.prepareFirst(phone)
        step = firstMerge == nil ? .finished(key: nil) : .merge
    }

    private func phone() async throws -> DriveSyncEngine.Phone {
        try await PhoneData.requirePodcasts()
        // A library that could not be read looks empty. That is no list of deletions.
        try library.saveNow()
        return current
    }

    private var current: DriveSyncEngine.Phone {
        DriveSyncEngine.Phone(data: PhoneData(library: library), played: library.listening.last)
    }

    /// Puts the merged records into the library. If the user or playback keeps
    /// changing it meanwhile, the rest waits for the next pass.
    private func adopt() async throws -> Int {
        guard let engine else { return 0 }
        for _ in 0..<5 {
            let phone = current
            let playing = player.isPlaying ? player.current : nil
            let incoming = try await engine.incoming(phone, playing: playing)
            guard current == phone, (player.isPlaying ? player.current : nil) == playing else { continue }
            let old = library.positions
            if incoming.phone != phone.data { try incoming.phone.write(to: library) }
            player.adoptSyncedPosition(replacing: old)
            try await engine.settle(incoming, before: phone.data)
            return incoming.changes
        }
        return 0
    }

    // MARK: Running

    @discardableResult
    private func command(
        _ work: @escaping @MainActor (DriveSyncEngine, GoogleAccount) async throws -> Void
    ) async -> Bool {
        guard let engine, let account else { return false }
        // A background pass is short. The command waits for it instead of failing.
        await running?.value
        let error = await run { try await work(engine, account) }
        if let error { show(error) }
        return error == nil
    }

    private func stepCommand(_ work: @escaping @MainActor (DriveSyncEngine) async throws -> Void) async {
        guard let engine else { return }
        await running?.value
        stepError = nil
        let error = await run { try await work(engine) }
        stepError = error?.localizedDescription
    }

    private func show(_ error: any Error) {
        notice = SyncNotice(title: String(localized: "Sinhronizacija ni uspela"), message: error.localizedDescription)
    }

    /// - Returns: the error, or nil after a success or a cancellation.
    @discardableResult
    private func run(_ work: @escaping @MainActor () async throws -> Void) async -> (any Error)? {
        guard !isWorking else { return DriveError.concurrent }
        isWorking = true
        var problem: (any Error)?
        let task = Task {
            do {
                try await work()
                failure = nil
            } catch is CancellationError {
                return
            } catch {
                problem = error
                failure = error as? DriveError ?? .local
            }
        }
        running = task
        await withTaskCancellationHandler { await task.value } onCancel: { task.cancel() }
        running = nil
        isWorking = false
        await refresh()
        if isStale {
            isStale = false
            trigger(.stopped)
        }
        return problem
    }
}
