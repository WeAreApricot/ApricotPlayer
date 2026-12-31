import Foundation
import Observation

/// The smart lists the user made. A file that cannot be read is never overwritten.
@MainActor @Observable
final class SmartListStore {
    static let shared = SmartListStore()

    private(set) var lists: [SmartList] = []
    var message: String?

    @ObservationIgnored private let file: URL
    @ObservationIgnored private var canWrite = true

    init(file: URL = .applicationSupportDirectory.appending(path: "smart-lists-v1.json")) {
        self.file = file
        guard FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) else { return }
        do {
            lists = try JSONDecoder().decode([SmartList].self, from: Data(contentsOf: file))
        } catch {
            canWrite = false
            message = String(localized: "Pametnih seznamov ni mogoče prebrati. Shranjevanje je ustavljeno, da se ne prepišejo.")
        }
    }

    /// Adds a list or replaces the one with the same id. `false` when it was
    /// not saved; the lists then stay as they were.
    @discardableResult
    func save(_ list: SmartList) -> Bool {
        var changed = lists
        if let index = changed.firstIndex(where: { $0.id == list.id }) {
            changed[index] = list
        } else {
            changed.append(list)
        }
        return write(changed)
    }

    @discardableResult
    func delete(_ id: SmartList.ID) -> Bool {
        write(lists.filter { $0.id != id })
    }

    /// Throws when the lists could not be read, so a backup is never silently empty.
    func contents() throws -> [SmartList] {
        guard canWrite else { throw SyncError.localStorage }
        return lists
    }

    func replace(with changed: [SmartList]) throws {
        guard write(changed) else { throw SyncError.localStorage }
    }

    /// Also works when the file could not be read, because the user asked to delete it.
    func erase() throws {
        canWrite = true
        message = nil
        try replace(with: [])
    }

    private func write(_ changed: [SmartList]) -> Bool {
        guard canWrite else {
            message = String(localized: "Pametnih seznamov ni mogoče shraniti, ker obstoječih ni bilo mogoče prebrati.")
            return false
        }
        do {
            try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(changed).write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
            lists = changed
            return true
        } catch {
            message = String(localized: "Pametnega seznama ni mogoče shraniti. Preveri prostor na napravi.")
            return false
        }
    }
}
