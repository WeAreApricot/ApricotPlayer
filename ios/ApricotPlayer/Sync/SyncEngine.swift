import Foundation

/// Reads and writes both sides. The blocking file work never runs on the main actor.
struct SyncEngine: Sendable {
    /// The computer's side is written. The phone's changes come next.
    struct Written: Sendable {
        let changes: [SyncChange]
        let held: Set<SyncKey>
        let marker: SyncFolder.Marker?
    }

    let store: SyncStore

    @concurrent
    func state() async throws -> (state: SyncState, hasBackup: Bool) {
        (try store.state(), store.hasBackup)
    }

    @concurrent
    func remember(folder url: URL) async throws -> SyncState {
        var state = try store.state()
        state.folder = try SyncFolder(url: url).access {
            do { return try url.bookmarkData() } catch { throw SyncError.folderUnavailable }
        }
        state.folderName = url.lastPathComponent
        try store.save(state)
        return state
    }

    @concurrent
    func preview(phone: PhoneData) async throws -> SyncPreview {
        let state = try store.state()
        guard let url = Self.resolve(state.folder) else { throw SyncError.folderUnavailable }
        let folder = SyncFolder(url: url)
        let contents = try folder.access { try folder.read() }
        var phone = phone
        phone.recall(state.episodes)
        let base = phone.withoutDoubtfulDeletions(state.base(for: contents.marker), after: state.episodes)
        return SyncPreview(
            phone: phone, desktop: try DesktopData(files: contents.files), contents: contents,
            folder: url, base: base
        )
    }

    @concurrent
    func read(_ files: [URL]) async throws -> SyncImport {
        SyncImport(parts: try files.map { file in
            let isScoped = file.startAccessingSecurityScopedResource()
            defer { if isScoped { file.stopAccessingSecurityScopedResource() } }
            let name = file.lastPathComponent
            let isArchive = file.pathExtension.lowercased() == "apricot"
            let category = SyncCategory(importedFileName: name)
            guard isArchive || category != nil else { throw SyncError.unknownFile(name) }
            guard let data = try SyncFolder.read(file, limit: DesktopData.sizeLimit * (isArchive ? 2 : 1)) else {
                throw SyncError.unreadable(name)
            }
            if let category { return .ready(try DesktopData(files: [category: data])) }
            do {
                return .ready(try DesktopArchive.read(data, name: name))
            } catch SyncError.encryptedArchive {
                return .locked(name: name, archive: data)
            }
        })
    }

    /// Opens the first encrypted backup. Nothing is saved.
    @concurrent
    func unlock(_ files: SyncImport, secret: String) async throws -> SyncImport {
        var files = files
        for (index, part) in files.parts.enumerated() {
            guard case .locked(let name, let archive) = part else { continue }
            files.parts[index] = .ready(try DesktopArchive.read(archive, name: name, secret: secret))
            break
        }
        return files
    }

    @concurrent
    func preview(phone: PhoneData, importing files: SyncImport) async throws -> SyncPreview {
        var desktop = DesktopData()
        for part in files.parts {
            guard case .ready(let data) = part else { throw SyncError.encryptedArchive }
            for (category, document) in data.documents { try desktop.insert(document, for: category) }
        }
        return SyncPreview(
            phone: phone, desktop: desktop, contents: SyncFolder.Contents(), folder: nil, base: nil
        )
    }

    /// Saves the backup, then writes the computer's files.
    /// - Parameter played: when each track was last played, by its ID.
    @concurrent
    func write(
        _ preview: SyncPreview, decision: SyncDecision, phone: PhoneData, played: [String: Date] = [:]
    ) async throws -> Written {
        let plan = preview.plan
        var phone = phone
        phone.memory = preview.episodes
        let held = plan.drift(in: phone.snapshot(hiding: preview.blocked))
        let changes = plan.changes(choices: decision.choices, deleting: decision.deleting)
            .filter { !held.contains($0.record) }
        let now = Date.now
        guard let url = preview.folder else {
            try store.save(SyncBackup(date: now, phone: phone, folder: nil, files: []))
            return Written(changes: changes, held: held, marker: nil)
        }

        var desktop = preview.desktop
        let written = desktop.apply(
            changes, source: plan.phone.tracks, hiding: preview.blocked, now: now,
            played: HistoryTimes.byAddress(phone.history, played: played, hiding: preview.blocked),
            history: plan.phone.order[.history] ?? []
        )
        var files = SyncCategory.allCases.filter(written.contains).map {
            SyncFileChange(name: $0.fileName, before: preview.contents.files[$0], after: desktop.encoded($0))
        }
        let marker = SyncFolder.Marker(pair: preview.contents.marker?.pair ?? UUID(), generation: UUID())
        // Last, so an interrupted sync never looks finished.
        files.append(SyncFileChange(
            name: SyncFolder.markerName, before: preview.contents.markerData, after: try JSONEncoder().encode(marker)
        ))
        let folder = SyncFolder(url: url)
        try folder.access {
            // Files that stay as they are must be current too: the plan used them.
            for category in SyncCategory.allCases
            where try folder.data(category.fileName) != preview.contents.files[category] {
                throw SyncError.changed
            }
            try store.save(SyncBackup(date: now, phone: phone, folder: try? url.bookmarkData(), files: files))
            try folder.replace(files)
        }
        return Written(changes: changes, held: held, marker: marker)
    }

    /// Only after the phone has its changes. Without this step the next sync
    /// just adds and deletes nothing.
    /// - Parameter episodes: what the phone knows with its changes.
    @concurrent
    func finish(
        _ preview: SyncPreview, decision: SyncDecision, written: Written, late: Set<SyncKey>,
        episodes: EpisodeMemory? = nil
    ) async throws -> SyncState {
        var state = try store.state()
        if let marker = written.marker {
            state.episodes = episodes ?? preview.episodes
            state.pairs[marker.pair] = SyncState.Pair(
                generation: marker.generation,
                base: preview.plan.nextBase(
                    choices: decision.choices, deleting: decision.deleting, holding: written.held.union(late)
                )
            )
        }
        state.lastSync = .now
        try store.save(state)
        return state
    }

    /// Restores the computer's files if nobody changed them since.
    /// - Returns: the phone's data to restore, and whether the files were restored.
    @concurrent
    func undo(phone: PhoneData) async throws -> (phone: PhoneData, restoredFiles: Bool) {
        guard let backup = try store.latestBackup() else { throw SyncError.nothingToUndo }
        let inverse = backup.files.map { SyncFileChange(name: $0.name, before: $0.after, after: $0.before) }
        // The undo can be undone as well.
        try store.save(SyncBackup(date: .now, phone: phone, folder: backup.folder, files: inverse))
        guard !inverse.isEmpty else { return (backup.phone, true) }
        // The shared state no longer holds. The next sync only adds.
        var state = try store.state()
        state.pairs = [:]
        try store.save(state)
        guard let url = Self.resolve(backup.folder) else { return (backup.phone, false) }
        let folder = SyncFolder(url: url)
        let restored: Void? = try? folder.access { try folder.replace(inverse) }
        return (backup.phone, restored != nil)
    }

    private static func resolve(_ bookmark: Data?) -> URL? {
        var isStale = false
        return bookmark.flatMap { try? URL(resolvingBookmarkData: $0, bookmarkDataIsStale: &isStale) }
    }
}
