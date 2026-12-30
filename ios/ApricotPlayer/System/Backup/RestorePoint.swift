import Foundation

/// The state before a restore. It makes the restore safe when iOS ends the app in the middle, and lets the user take it back.
/// It can hold private addresses, so it stays in the app and out of every device backup.
@MainActor
struct RestorePoint {
    private struct Saved: Codable, Sendable {
        var isFinished = false
        var contents: PhoneContents
    }

    /// The restore of this process. Its unfinished file is not a sign of an interruption.
    private static var isWorking = false

    let file: URL

    init(file: URL = .applicationSupportDirectory.appending(path: "Backup/restore-point.json")) { self.file = file }

    /// Whether the last restore can be taken back.
    var isAvailable: Bool { FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) }

    /// Replaces the data with the backup, or leaves everything as it was.
    func restore(_ backup: PhoneBackup, to stores: PhoneStores) async throws {
        try await replace(in: stores) { backup.contents.withoutPrivateItems().contents.keepingPrivateItems(of: $0) }
    }

    /// Returns to the state before the last restore. Calling it again returns to the restored state.
    func undo(in stores: PhoneStores) async throws {
        let saved = try await Self.read(file)
        try await replace(in: stores) { _ in saved.contents }
    }

    /// Finishes the way back when the app ended in the middle of a restore.
    func recoverIfInterrupted(stores: PhoneStores) async {
        guard !Self.isWorking, isAvailable else { return }
        Self.isWorking = true
        defer { Self.isWorking = false }
        do {
            let saved = try await Self.read(file)
            guard !saved.isFinished else { return }
            try await stores.write(saved.contents)
            remove()
            stores.library.message = String(localized: "Obnovitev varnostne kopije je bila prekinjena. Vrnjeno je prejšnje stanje.")
        } catch {
            ErrorLog.shared.record(.backup, error)
        }
    }

    func remove() { try? FileManager.default.removeItem(at: file) }

    private func replace(in stores: PhoneStores, with next: (PhoneContents) -> PhoneContents) async throws {
        guard !Self.isWorking else { return }
        Self.isWorking = true
        defer { Self.isWorking = false }
        let before: PhoneContents
        do {
            before = try await stores.read()
        } catch {
            ErrorLog.shared.record(.backup, error)
            throw BackupError.unreadableData
        }
        let after = next(before)
        let previous = try? Data(contentsOf: file)
        do {
            try await Self.write(Saved(contents: before), to: file)
        } catch {
            ErrorLog.shared.record(.backup, error)
            throw BackupError.restoreUndone
        }
        do {
            try await stores.write(after)
            try await Self.write(Saved(isFinished: true, contents: before), to: file)
        } catch {
            ErrorLog.shared.record(.backup, error)
            do {
                try await stores.write(before)
            } catch {
                ErrorLog.shared.record(.backup, error)
                throw BackupError.restoreBroken
            }
            // The earlier restore can still be taken back.
            if let previous { try? previous.write(to: file, options: .atomic) } else { remove() }
            throw BackupError.restoreUndone
        }
    }

    @concurrent
    private static func read(_ file: URL) async throws -> Saved {
        try JSONDecoder().decode(Saved.self, from: Data(contentsOf: file))
    }

    @concurrent
    private static func write(_ saved: Saved, to file: URL) async throws {
        var folder = file.deletingLastPathComponent()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try folder.setResourceValues(values)
        try JSONEncoder().encode(saved).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
