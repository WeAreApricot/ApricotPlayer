import Foundation

/// Hands items from the share sheet to the app. A batch is one folder that appears whole, by a rename,
/// and stays until the app has saved its contents. The app gives every item an identity made from the
/// batch, so reading a batch twice after an interruption changes nothing.
struct ShareInbox: Sendable {
    /// A batch that is still being written. The app does not see it.
    struct Draft: Sendable {
        let id: UUID
        let folder: URL

        /// Copies a file and returns its name in the batch. Call before the system takes the original away.
        func add(_ file: URL, number: Int, fileExtension: String) throws -> String {
            let name = "\(number).\(fileExtension)"
            try FileManager.default.copyItem(at: file, to: folder.appending(path: name))
            return name
        }

        func discard() { try? FileManager.default.removeItem(at: folder) }
    }

    private static let draftPrefix = "draft-"
    private static let description = "batch.json"

    let directory: URL

    /// The inbox of this installation, or `nil` when the shared folder is not available.
    static var current: ShareInbox? {
        AppGroup.directory.map { ShareInbox(directory: $0.appending(path: "Inbox", directoryHint: .isDirectory)) }
    }

    // MARK: Share sheet

    func begin() throws -> Draft {
        let id = UUID()
        let folder = directory.appending(path: Self.draftPrefix + id.uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return Draft(id: id, folder: folder)
    }

    func commit(_ draft: Draft, action: SharedBatch.Action, contents: [SharedBatch.Content]) throws {
        let batch = SharedBatch(id: draft.id, date: .now, action: action, contents: contents)
        try JSONEncoder().encode(batch).write(to: draft.folder.appending(path: Self.description), options: .atomic)
        try FileManager.default.moveItem(at: draft.folder, to: folder(of: draft.id))
    }

    // MARK: App

    /// Complete batches, oldest first.
    func waiting() -> [SharedBatch] {
        folders()
            .filter { !$0.lastPathComponent.hasPrefix(Self.draftPrefix) }
            .compactMap { folder in
                guard let data = try? Data(contentsOf: folder.appending(path: Self.description)) else { return nil }
                return try? JSONDecoder().decode(SharedBatch.self, from: data)
            }
            .sorted { $0.date < $1.date }
    }

    func file(_ name: String, of batch: SharedBatch) -> URL { folder(of: batch.id).appending(path: name) }

    func remove(_ batch: SharedBatch) throws { try FileManager.default.removeItem(at: folder(of: batch.id)) }

    /// Clears copies the share sheet could not finish. A recent one may still be in progress.
    func removeAbandonedDrafts(olderThan age: TimeInterval = 24 * 3600) {
        for folder in folders() where folder.lastPathComponent.hasPrefix(Self.draftPrefix) {
            let created = (try? folder.resourceValues(forKeys: [.creationDateKey]))?.creationDate ?? .now
            if created.timeIntervalSinceNow < -age { try? FileManager.default.removeItem(at: folder) }
        }
    }

    private func folder(of id: UUID) -> URL { directory.appending(path: id.uuidString, directoryHint: .isDirectory) }

    private func folders() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.creationDateKey])) ?? []
    }
}
