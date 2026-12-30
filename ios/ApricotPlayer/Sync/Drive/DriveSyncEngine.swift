import Foundation

/// Syncs the phone with Google Drive in three steps. `capture` writes the
/// phone's changes into desktop files, `pass` merges these files with Google
/// Drive, `incoming` compares the result with the phone again. Only one runs
/// at a time, `DriveSyncModel` sees to that.
actor DriveSyncEngine {
    /// The phone's lists and when each item was last played.
    struct Phone: Equatable, Sendable {
        var data: PhoneData
        var played: [String: Date] = [:]
    }

    struct Incoming: Sendable {
        let phone: PhoneData
        let changes: Int
        fileprivate let episodes: EpisodeMemory
        fileprivate let base: SyncRecords
    }

    /// Merged and ready to upload.
    private struct Prepared {
        let answer: DriveBridge.Answer
        let state: DriveState
        let stamp: GoogleDrive.Stamp?
    }

    private struct Keys: Codable, Equatable {
        var current: [String: String] = [:]
        /// Those of the state that undo brings back.
        var previous: [String: String] = [:]

        var all: [String: String] { current.merging(previous) { first, _ in first } }
    }

    private static let keyName = "drive.keys"
    private let store: DriveStore
    private let drive: GoogleDrive
    private let secrets: any SecretStore
    /// The merge the user is looking at, and the phone it was made for.
    private var first: (prepared: Prepared, phone: Phone)?

    init(store: DriveStore, drive: GoogleDrive, secrets: any SecretStore) {
        self.store = store
        self.drive = drive
        self.secrets = secrets
    }

    // MARK: Connection and settings

    func status() throws -> DriveStatus? {
        try store.recover()
        guard store.isConnected else { return nil }
        let state = try DriveBridge.call(.init(root: path(store.data), secrets: keys().all)).state
        return DriveStatus(state: state, isAutomatic: try store.record().isAutomatic, canUndo: store.canUndo)
    }

    func inspect() async throws -> DriveCloud {
        guard let stamp = try await drive.stamp() else { return .empty }
        return try DriveEnvelope.read(try await drive.download(stamp)).isEncrypted ? .encrypted : .plain
    }

    /// Prepares this device. Nothing reaches Google Drive before the first pass.
    func connect(_ setup: DriveSetup, to cloud: DriveCloud) throws {
        if !store.isConnected {
            try store.create()
            try store.save(DriveStore.Record())
        }
        try edit(.init(name: setup.name, categories: Set(SyncCategory.allCases), encrypt: setup.secret != nil))
        if let secret = setup.secret { try use(secret, recovery: cloud == .encrypted && Self.looksLikeKey(secret)) }
    }

    /// After the password was changed on another device.
    func unlock(_ secret: String) throws { try use(secret, recovery: Self.looksLikeKey(secret)) }

    func rename(_ name: String) throws { try edit(.init(name: name)) }
    func setCategories(_ categories: Set<SyncCategory>) throws { try edit(.init(categories: categories)) }

    func setAutomatic(_ isAutomatic: Bool) throws {
        var record = try store.record()
        record.isAutomatic = isAutomatic
        try store.save(record)
    }

    /// A backup is about to replace the phone's lists. What it does not have is not deleted, and
    /// its old values do not replace newer ones, so the next sync only joins both sides.
    /// - Returns: whether automatic sync was on.
    func pauseForRestore() throws -> Bool {
        var record = try store.record()
        let wasAutomatic = record.isAutomatic
        record.isAutomatic = false
        record.restoredAt = .now
        try store.save(record)
        // Empty, not gone: it still names the files that must exist.
        if try store.base(in: store.data) != nil { try store.save([:], in: store.data) }
        return wasAutomatic
    }

    func recoveryKey() throws -> String? {
        guard let name = try status()?.state.code else { return nil }
        return try keys().all[name]
    }

    /// The data on the phone and in Google Drive stays.
    func disconnect() throws {
        discardFirst()
        try store.removeAll()
        do { try secrets.remove(Self.keyName) } catch { throw DriveError.local }
    }

    // MARK: Phone to files

    /// Also useful without a connection: the file dates tell later when the
    /// phone changed, so the newest listen wins even if it is sent late.
    /// - Parameter beforeRestore: the lists are about to be replaced. Their progress must be in
    ///   the files first, or an undone restore is followed by Google Drive's older values.
    func capture(_ phone: Phone, beforeRestore: Bool = false) throws {
        let known = try store.episodes()
        var phone = phone
        phone.data.recall(known)
        let (desktop, files) = try store.contents(of: store.data)
        var record = try store.record()
        let base = try store.base(in: store.data)
        // Without the last shared state deletions cannot be told from additions.
        guard base != nil || record.stamp == nil else { throw DriveError.local }
        let blocked = phone.data.privateAddresses.union(desktop.privateAddresses)
        let plan = SyncPlan(
            phone: try limited(phone.data.snapshot(hiding: blocked)), computer: desktop.snapshot(hiding: blocked),
            base: phone.data.withoutDoubtfulDeletions(base?.records, after: known)
        )
        let restoredAt = record.restoredAt
        let recent: Set<String> = restoredAt.map { restoredAt in
            Set(phone.played.filter { $0.value > restoredAt }.keys.compactMap {
                phone.data.memory.addresses[$0] ?? SyncAddress.portable($0)
            })
        } ?? []
        // Both changed only if the last sync did not reach the phone's lists.
        // What the user did on the phone came later, but not what came from a backup.
        let choices = plan.conflicts.reduce(into: [SyncKey: SyncConflict.Choice]()) { choices, conflict in
            let isRestored = restoredAt != nil
                && !(conflict.id.category == .positions && recent.contains(conflict.id.key))
            choices[conflict.id] = conflict.joined != nil ? .both : isRestored ? .computer : .phone
        }
        var changes = plan.changes(choices: choices, deleting: true)
        // After a restore that was not synced yet, only what was heard since is the listener's own.
        if beforeRestore, restoredAt != nil {
            changes = changes.filter { $0.category == .positions && recent.contains($0.key) }
        }
        var result = desktop
        let played = HistoryTimes.byAddress(phone.data.history, played: phone.played, hiding: blocked)
        var written = result.apply(
            changes, source: plan.phone.tracks, hiding: blocked, now: .now, played: played,
            history: plan.phone.order[.history] ?? []
        )
        if plan.phone.records[.history] != nil {
            if let history = HistoryTimes.refresh(result.documents[.history], played: played, hiding: blocked) {
                try result.insert(history, for: .history)
                written.insert(.history)
            }
        }
        if !written.isEmpty {
            record.hasChanges = true
            try store.save(record)
            do {
                try SyncFolder(url: store.data).replace(written.map {
                    SyncFileChange(name: $0.fileName, before: files[$0], after: result.encoded($0))
                })
            } catch { throw DriveError.local }
        }
        var records = plan.nextBase(choices: choices, deleting: true, holding: [])
        // What the files have and the phone does not is still on its way there.
        for change in changes where change.target == .phone { records[change.category, default: [:]][change.key] = change.old }
        // The first merge dates every position by this file, also when an earlier capture wrote it.
        if try DriveBridge.call(.init(root: path(store.data))).state.last == nil {
            try backdate(result.documents[.positions], of: phone, hiding: blocked)
        }
        // First, because the next capture relies on it as soon as there is a base.
        try store.save(phone.data.memory)
        // Before a restore nothing counts as shared any more, so nothing it lacks is ever deleted elsewhere.
        try store.save(beforeRestore ? [:] : records, in: store.data)
        if restoredAt != nil, !beforeRestore {
            record.restoredAt = nil
            try store.save(record)
        }
    }

    /// Positions that were never synced count as old as the oldest one among them, so none beats
    /// a newer one of another device. One without a known time makes that the start of time.
    private func backdate(_ positions: JSONValue?, of phone: Phone, hiding blocked: Set<String>) throws {
        guard let keys = positions?.fields?.keys, !keys.isEmpty else { return }
        var dates = HistoryTimes.byAddress(phone.data.everyTrack, played: phone.played, hiding: blocked)
        // Episodes whose podcast is gone, and positions under the address itself.
        for (id, date) in phone.played {
            guard let address = phone.data.memory.addresses[id] ?? SyncAddress.portable(id) else { continue }
            dates[address] = max(dates[address] ?? date, date)
        }
        let oldest = keys.map { key in
            SyncAddress.portable(key).flatMap { dates[$0] } ?? Date(timeIntervalSince1970: 0)
        }.min()
        do {
            try FileManager.default.setAttributes(
                [.modificationDate: oldest ?? Date(timeIntervalSince1970: 0)],
                ofItemAtPath: path(store.data.appending(path: SyncCategory.positions.fileName))
            )
        } catch { throw DriveError.local }
    }

    // MARK: Files and Google Drive

    /// - Returns: false when both sides already matched.
    func pass(_ job: DriveBridge.Job) async throws -> Bool {
        discardFirst()
        for attempt in 0..<4 {
            do {
                let stamp = try await drive.stamp()
                if job == .sync, try matches(stamp) { return false }
                let prepared = try await prepare(job, stamp: stamp)
                try await finish(prepared)
                return true
            } catch DriveError.concurrent {
                // Another device wrote first. Merge with its data instead.
                store.dropWork()
                try await drive.sleep(.milliseconds(500 << attempt))
            } catch {
                store.dropWork()
                throw error
            }
        }
        throw DriveError.concurrent
    }

    /// Merges for the first time without writing anything.
    /// - Returns: nil when another device has to approve this one first.
    func prepareFirst(_ phone: Phone) async throws -> DriveFirstMerge? {
        discardFirst()
        do {
            let stamp = try await drive.stamp()
            let prepared = try await prepare(.sync, stamp: stamp)
            if prepared.answer.message == "drive_pending" {
                try await finish(prepared)
                try store.settle(undo: nil)
                try tidyKeys()
                return nil
            }
            let preview = try compare(phone, with: prepared)
            first = (prepared, phone)
            return preview
        } catch {
            store.dropWork()
            throw error
        }
    }

    /// The user agreed to the first merge, exactly as it was shown. If the phone or Google Drive
    /// changed since, nothing is written and `DriveError.changed` asks for a new preview.
    /// - Parameter current: the opened item. Its position moves all the time and waits for the next sync.
    func confirmFirst(_ phone: Phone, current: Track?) async throws {
        guard let (prepared, seen) = first else { throw DriveError.changed }
        guard Self.compared(phone, without: current) == Self.compared(seen, without: current) else {
            discardFirst()
            throw DriveError.changed
        }
        first = nil
        do {
            guard try await drive.stamp() == prepared.stamp else { throw DriveError.changed }
            try await finish(prepared)
        } catch {
            store.dropWork()
            throw error as? DriveError == .concurrent ? DriveError.changed : error
        }
    }

    /// What the preview depended on. A refresh of the podcasts changes only `tracks`.
    private static func compared(_ phone: Phone, without current: Track?) -> Phone {
        var phone = phone
        phone.data.tracks = []
        if let current {
            phone.data.positions[current.id] = nil
            if let address = SyncAddress.portable(current.url.absoluteString) { phone.data.positions[address] = nil }
        }
        return phone
    }

    func discardFirst() {
        guard first != nil else { return }
        first = nil
        store.dropWork()
    }

    // MARK: Files to phone

    /// - Parameter playing: the item that is playing now. Its position belongs
    ///   to the listener here and is not replaced.
    func incoming(_ phone: Phone, playing: Track?) throws -> Incoming {
        let original = phone.data.memory
        var phone = phone
        phone.data.recall(try store.episodes())
        let desktop = try store.contents(of: store.data).desktop
        let base = try store.base(in: store.data)?.records
        let blocked = phone.data.privateAddresses.union(desktop.privateAddresses)
        let plan = SyncPlan(
            phone: try limited(phone.data.snapshot(hiding: blocked)), computer: desktop.snapshot(hiding: blocked), base: base
        )
        let playingKey = playing.flatMap { PhoneData.address(of: $0, hiding: blocked) }
            .map { SyncKey(category: .positions, key: $0) }
        let all = plan.changes(choices: [:], deleting: true)
        let changes = all.filter { $0.target == .phone && $0.record != playingKey }
        // What changed on the phone meanwhile waits for the next capture.
        var held = Set(all.filter { $0.target == .computer }.map(\.record))
        if let playingKey { held.insert(playingKey) }

        var next = phone.data
        next.apply(changes, source: plan.computer.tracks, hiding: blocked)
        if plan.phone.records[.history] != nil {
            next.history = Array(HistoryTimes.ordered(
                next.history, by: desktop.documents[.history], played: phone.played, hiding: blocked
            ).prefix(500))
        }
        // An episode whose podcast is gone can also be here under its address. Both resume at the same place.
        let known = Set(next.everyTrack.map(\.id))
        for (id, address) in phone.data.memory.addresses
        where !known.contains(id) && !blocked.contains(address) && address != playingKey?.key
            && (known.contains(address) || next.positions[address] != nil) {
            guard let seconds = next.positions[address] ?? next.positions[id] else { continue }
            next.positions[address] = seconds
            next.positions[id] = seconds
        }
        // With the positions that came just now.
        next.recall(phone.data.memory)
        let episodes = next.memory
        next.memory = original
        return Incoming(
            phone: next, changes: changes.count, episodes: episodes, base: plan.nextBase(choices: [:], deleting: true, holding: held)
        )
    }

    /// Call after the phone saved `incoming`.
    func settle(_ incoming: Incoming, before phone: PhoneData) throws {
        try store.save(incoming.episodes)
        try store.save(incoming.base, in: store.data)
        try store.settle(undo: incoming.phone == phone ? nil : phone)
        try tidyKeys()
    }

    /// Goes back to before the last sync that changed the phone. Google Drive
    /// and the other devices keep everything, so the next sync brings it again.
    func undo() throws -> PhoneData {
        guard store.canUndo else { throw DriveError.local }
        discardFirst()
        var record = try store.record()
        record.stamp = nil
        record.hasChanges = true
        record.isAutomatic = false
        try store.save(record)
        let phone = try store.undo()
        try tidyKeys()
        return phone
    }

    // MARK: Steps

    /// Nothing changed since the last pass, which costs only two small requests.
    /// Once an hour a full pass tells the other devices that this one is in use.
    private func matches(_ stamp: GoogleDrive.Stamp?) throws -> Bool {
        let record = try store.record()
        guard let stamp, let ranAt = record.ranAt, !record.hasChanges else { return false }
        return record.stamp?.etag == stamp.etag && record.stamp?.id == stamp.id && ranAt.timeIntervalSinceNow > -3600
    }

    private func prepare(_ job: DriveBridge.Job, stamp: GoogleDrive.Stamp?) async throws -> Prepared {
        let current = try DriveBridge.call(.init(root: path(store.data), secrets: keys().all)).state
        var content: Data?
        if let stamp {
            let data = try await drive.download(stamp)
            if current.encrypt, try !DriveEnvelope.read(data).isEncrypted { throw DriveError.encryptionOff }
            content = data
        }
        try Task.checkCancellation()

        let work = try store.makeWork()
        let remote = try content.flatMap { data in try stamp.map { try keep(data, as: $0) } }
        let (answer, state) = try DriveBridge.call(.init(
            root: path(work), secrets: keys().all,
            run: .init(job: job, remote: remote, outbox: path(store.outbox))
        ))
        return Prepared(answer: answer, state: state, stamp: stamp)
    }

    /// The download next to the outbox, for the engine to read.
    private func keep(_ data: Data, as stamp: GoogleDrive.Stamp) throws -> DriveBridge.Request.Remote {
        let file = store.outbox.appending(path: "remote.bin")
        do { try data.write(to: file) } catch { throw DriveError.local }
        return .init(id: stamp.id, superseded: stamp.superseded, file: path(file))
    }

    /// Uploads, then puts the merged files in place. If the upload fails,
    /// nothing here changes. If the app stops right after it, the next sync
    /// finds the same values on both sides.
    private func finish(_ prepared: Prepared) async throws {
        let answer = prepared.answer
        var stamp = prepared.stamp
        if let file = answer.published {
            stamp = try await drive.publish(try contents(file), replacing: prepared.stamp)
        }
        if stamp != prepared.stamp {
            _ = try DriveBridge.call(.init(
                root: path(store.work), secrets: answer.secrets, edit: .init(remoteID: stamp?.id)
            ))
        }
        // Before the state that names them. `tidyKeys` drops the unused ones.
        try save(Keys(current: answer.secrets, previous: try keys().all))
        try store.keepWork()
        var record = try store.record()
        record.stamp = stamp
        record.ranAt = .now
        record.hasChanges = false
        try store.save(record)
    }

    private func compare(_ phone: Phone, with prepared: Prepared) throws -> DriveFirstMerge {
        var phone = phone
        phone.data.recall(try store.episodes())
        // The engine fills an empty folder with exactly what Google Drive has.
        let peek = try store.makePeek()
        let result = try store.contents(of: store.work).desktop
        var remote = DesktopData()
        if let stamp = prepared.stamp {
            let file = path(store.outbox.appending(path: "remote.bin"))
            let outbox = peek.appending(path: "Outbox", directoryHint: .isDirectory)
            do { try FileManager.default.createDirectory(at: outbox, withIntermediateDirectories: true) } catch {
                throw DriveError.local
            }
            _ = try DriveBridge.call(.init(
                root: path(peek), secrets: keys().all,
                run: .init(
                    job: .sync, remote: .init(id: stamp.id, superseded: stamp.superseded, file: file), outbox: path(outbox)
                )
            ))
            remote = try store.contents(of: peek).desktop
        }
        let blocked = [result.privateAddresses, remote.privateAddresses].reduce(phone.data.privateAddresses) { $0.union($1) }
        let mine = try limited(phone.data.snapshot(hiding: blocked))
        let merged = result.snapshot(hiding: blocked), there = remote.snapshot(hiding: blocked)
        // Undecided records stay as they are on both sides.
        let open = Set(prepared.state.conflicts.compactMap(\.record))
        let toPhone = SyncPlan(phone: mine, computer: merged, base: mine.records).changes(choices: [:], deleting: true)
            .filter { $0.target == .phone }
        let toDrive = SyncPlan(phone: merged, computer: there, base: there.records).changes(choices: [:], deleting: true)
            .filter { $0.target == .computer }
        return DriveFirstMerge(
            changes: (toPhone + toDrive).filter { !open.contains($0.record) },
            conflicts: prepared.state.conflicts.count, skipped: mine.skipped + there.skipped
        )
    }

    // MARK: Helpers

    /// Without the categories the user turned off.
    private func limited(_ snapshot: SyncSnapshot) throws -> SyncSnapshot {
        let enabled = try DriveBridge.call(.init(root: path(store.data))).state.categories
        var snapshot = snapshot
        for category in SyncCategory.allCases where !enabled.contains(category) { snapshot.records[category] = nil }
        return snapshot
    }

    private func edit(_ edit: DriveBridge.Request.Edit) throws {
        let old = try keys()
        let answer = try DriveBridge.call(.init(root: path(store.data), secrets: old.all, edit: edit)).answer
        try save(Keys(current: answer.secrets, previous: old.previous))
        var record = try store.record()
        record.hasChanges = true
        try store.save(record)
    }

    /// A secret always means encrypted data, also when a computer turned encryption on later.
    private func use(_ secret: String, recovery: Bool) throws {
        let text = recovery ? secret.trimmingCharacters(in: .whitespacesAndNewlines) : secret
        try edit(.init(encrypt: true, secret: .init(text: text, recovery: recovery)))
    }

    /// A recovery key is 32 random bytes in URL-safe Base64.
    private static func looksLikeKey(_ secret: String) -> Bool {
        let text = secret.trimmingCharacters(in: .whitespacesAndNewlines)
        return text.utf8.count == 43 && text.utf8.allSatisfy { byte in
            Character(Unicode.Scalar(byte)).isASCII && (Character(Unicode.Scalar(byte)).isLetter
                || Character(Unicode.Scalar(byte)).isNumber || byte == UInt8(ascii: "-") || byte == UInt8(ascii: "_"))
        }
    }

    private func keys() throws -> Keys {
        do {
            guard let data = try secrets.read(Self.keyName) else { return Keys() }
            return try JSONDecoder().decode(Keys.self, from: data)
        } catch { throw DriveError.local }
    }

    private func save(_ keys: Keys) throws {
        do { try secrets.write(try JSONEncoder().encode(keys), for: Self.keyName) } catch { throw DriveError.local }
    }

    /// Keeps only the secrets that the current state and undo still name.
    private func tidyKeys() throws {
        let old = try keys()
        func named(in folder: URL) throws -> [String: String] {
            try DriveBridge.call(.init(root: path(folder), secrets: old.all)).answer.secrets
        }
        let new = Keys(current: try named(in: store.data), previous: store.canUndo ? try named(in: store.before) : [:])
        if new != old { try save(new) }
    }

    private func contents(_ file: String) throws -> Data {
        do { return try Data(contentsOf: URL(filePath: file)) } catch { throw DriveError.local }
    }

    private func path(_ url: URL) -> String { url.path(percentEncoded: false) }
}
