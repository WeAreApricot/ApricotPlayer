import Foundation

/// The files of Google Drive sync. `Data` holds the synced records as desktop
/// files, including the ones the phone cannot show, and the engine's state.
/// A sync works on a copy, which replaces `Data` only after the upload.
struct DriveStore: Sendable {
    /// What the phone had when it last matched `Data`.
    struct Base: Codable, Sendable {
        var records: SyncRecords
        /// Files that must exist. A lost one is not a list of deletions.
        var files: Set<String> = []
    }

    struct Record: Codable, Sendable {
        var isAutomatic = true
        var stamp: GoogleDrive.Stamp?
        var ranAt: Date?
        /// `Data` has changes that are not in Google Drive yet.
        var hasChanges = true
        /// Set until the first sync after a backup was restored on the phone.
        var restoredAt: Date?
    }

    let directory: URL
    private static let engineState = "drive-sync-v1.json"
    private static let baseName = "phone-base.json"
    private static let phoneName = "phone-before.json"

    init(directory: URL = .applicationSupportDirectory.appending(path: "Sync/Drive", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    var data: URL { folder("Data") }
    var outbox: URL { folder("Outbox") }
    var work: URL { folder("Work") }
    private var peek: URL { folder("Peek") }
    private var replaced: URL { folder("Replaced") }
    var before: URL { folder("Before") }
    private var recordFile: URL { directory.appending(path: "record.json") }

    private var episodesFile: URL { directory.appending(path: "episodes.json") }

    private func folder(_ name: String) -> URL { directory.appending(path: name, directoryHint: .isDirectory) }
    private func exists(_ url: URL) -> Bool { FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) }

    var isConnected: Bool { exists(data.appending(path: Self.engineState)) }
    var canUndo: Bool { exists(before.appending(path: Self.phoneName)) }

    /// Finishes a replacement that was interrupted between its two steps.
    func recover() throws {
        try local {
            if !exists(data), exists(replaced) { try FileManager.default.moveItem(at: replaced, to: data) }
        }
    }

    func create() throws {
        try local {
            try FileManager.default.createDirectory(at: data, withIntermediateDirectories: true)
            var root = directory
            var values = URLResourceValues()
            // A restored phone connects anew. Its keys do not move with it.
            values.isExcludedFromBackup = true
            try root.setResourceValues(values)
        }
    }

    func removeAll() throws { try local { if exists(directory) { try FileManager.default.removeItem(at: directory) } } }

    // MARK: Record and base

    func record() throws -> Record {
        guard exists(recordFile) else { return Record() }
        return try local { try JSONDecoder().decode(Record.self, from: Data(contentsOf: recordFile)) }
    }

    func save(_ record: Record) throws { try write(record, to: recordFile) }

    func base(in folder: URL) throws -> Base? {
        let file = folder.appending(path: Self.baseName)
        guard exists(file) else { return nil }
        return try local { try JSONDecoder().decode(Base.self, from: Data(contentsOf: file)) }
    }

    func save(_ records: SyncRecords, in folder: URL) throws {
        let files = SyncCategory.allCases.map(\.fileName).filter { exists(folder.appending(path: $0)) }
        try write(Base(records: records, files: Set(files)), to: folder.appending(path: Self.baseName))
    }

    /// Not in `Data`, so undo does not forget it.
    func episodes() throws -> EpisodeMemory? {
        guard exists(episodesFile) else { return nil }
        return try local { try JSONDecoder().decode(EpisodeMemory.self, from: Data(contentsOf: episodesFile)) }
    }

    func save(_ episodes: EpisodeMemory) throws { try write(episodes, to: episodesFile) }

    // MARK: Desktop files

    func contents(of folder: URL) throws -> (desktop: DesktopData, files: [SyncCategory: Data]) {
        do {
            let reader = SyncFolder(url: folder)
            var files: [SyncCategory: Data] = [:]
            for category in SyncCategory.allCases { files[category] = try reader.data(category.fileName) }
            let known = try base(in: folder)?.files ?? []
            guard known.isSubset(of: files.keys.map(\.fileName)) else { throw DriveError.local }
            return (try DesktopData(files: files), files)
        } catch {
            throw DriveError.local
        }
    }

    // MARK: One sync

    /// A copy of `Data` with its file dates, which date the changes.
    func makeWork() throws -> URL {
        try local {
            try reset(outbox)
            if exists(work) { try FileManager.default.removeItem(at: work) }
            try FileManager.default.copyItem(at: data, to: work)
        }
        return work
    }

    /// A folder with only the engine's state, to read what Google Drive has.
    func makePeek() throws -> URL {
        try local {
            try reset(peek)
            try FileManager.default.copyItem(
                at: data.appending(path: Self.engineState), to: peek.appending(path: Self.engineState)
            )
        }
        return peek
    }

    /// Puts the finished copy in place. The old one waits for `settle`.
    func keepWork() throws {
        try local {
            if exists(replaced) { try FileManager.default.removeItem(at: replaced) }
            try FileManager.default.moveItem(at: data, to: replaced)
            try FileManager.default.moveItem(at: work, to: data)
        }
        dropWork()
    }

    func dropWork() {
        for folder in [work, outbox, peek] { try? FileManager.default.removeItem(at: folder) }
    }

    /// Keeps the state before the sync for undo, only if the phone changed.
    func settle(undo phone: PhoneData?) throws {
        guard exists(replaced) else { return }
        guard let phone else {
            try local { try FileManager.default.removeItem(at: replaced) }
            return
        }
        try write(phone, to: replaced.appending(path: Self.phoneName))
        try local {
            if exists(before) { try FileManager.default.removeItem(at: before) }
            try FileManager.default.moveItem(at: replaced, to: before)
        }
    }

    func undo() throws -> PhoneData {
        let phone = try local {
            try JSONDecoder().decode(PhoneData.self, from: Data(contentsOf: before.appending(path: Self.phoneName)))
        }
        try local {
            if exists(replaced) { try FileManager.default.removeItem(at: replaced) }
            try FileManager.default.moveItem(at: data, to: replaced)
            try FileManager.default.moveItem(at: before, to: data)
            try FileManager.default.removeItem(at: replaced)
            try FileManager.default.removeItem(at: data.appending(path: Self.phoneName))
        }
        return phone
    }

    // MARK: Helpers

    private func reset(_ folder: URL) throws {
        if exists(folder) { try FileManager.default.removeItem(at: folder) }
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    private func write(_ value: some Encodable, to file: URL) throws {
        try local {
            // Readable while the phone is locked, so stopping playback can sync.
            try JSONEncoder().encode(value)
                .write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }

    private func local<Result>(_ work: () throws -> Result) throws -> Result {
        do { return try work() } catch { throw DriveError.local }
    }
}
