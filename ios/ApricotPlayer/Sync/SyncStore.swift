import Foundation

/// Sync state and backups in the app's own storage. They can hold private
/// addresses of the library, so they are protected and left out of backups.
struct SyncStore: Sendable {
    private static let kept = 5
    let directory: URL

    init(directory: URL = .applicationSupportDirectory.appending(path: "Sync", directoryHint: .isDirectory)) {
        self.directory = directory
    }

    private var stateFile: URL { directory.appending(path: "state.json") }

    func state() throws -> SyncState {
        guard FileManager.default.fileExists(atPath: stateFile.path(percentEncoded: false)) else { return SyncState() }
        do {
            let state = try JSONDecoder().decode(SyncState.self, from: Data(contentsOf: stateFile))
            guard state.version == 1 else { throw SyncError.newerFormat }
            return state
        } catch let error as SyncError {
            throw error
        } catch {
            throw SyncError.localStorage
        }
    }

    func save(_ state: SyncState) throws { try write(state, to: stateFile) }

    func save(_ backup: SyncBackup) throws {
        let milliseconds = Int(backup.date.timeIntervalSince1970 * 1000)
        try write(backup, to: directory.appending(path: "backup-\(milliseconds).json"))
        for old in try backups().dropLast(Self.kept) { try? FileManager.default.removeItem(at: old) }
    }

    func latestBackup() throws -> SyncBackup? {
        guard let file = try backups().last else { return nil }
        do {
            return try JSONDecoder().decode(SyncBackup.self, from: Data(contentsOf: file))
        } catch {
            throw SyncError.localStorage
        }
    }

    var hasBackup: Bool { (try? backups().isEmpty) == false }

    private func backups() throws -> [URL] {
        guard FileManager.default.fileExists(atPath: directory.path(percentEncoded: false)) else { return [] }
        do {
            return try FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
                .filter { $0.lastPathComponent.hasPrefix("backup-") }
                .sorted { $0.lastPathComponent < $1.lastPathComponent }
        } catch {
            throw SyncError.localStorage
        }
    }

    private func write(_ value: some Encodable, to file: URL) throws {
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            var folder = directory
            var values = URLResourceValues()
            values.isExcludedFromBackup = true
            try folder.setResourceValues(values)
            let data = try JSONEncoder().encode(value)
            #if os(iOS)
            try data.write(to: file, options: [.atomic, .completeFileProtectionUnlessOpen])
            #else
            try data.write(to: file, options: .atomic)
            #endif
        } catch {
            throw SyncError.localStorage
        }
    }
}
