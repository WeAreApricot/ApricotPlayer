import Foundation

/// Reads a chosen folder. Servers can be slow, so nothing here runs on the main actor.
enum FolderReader {
    /// A longer list would make the queue slow to save.
    static let limit = 5_000

    /// Opens the saved permission. The second value replaces a permission that is about to expire.
    @concurrent
    static func open(_ source: FolderSource) async throws -> (root: URL, renewed: Data?) {
        var isStale = false
        guard let root = try? URL(
            resolvingBookmarkData: source.bookmark, options: .withoutImplicitStartAccessing,
            relativeTo: nil, bookmarkDataIsStale: &isStale
        ) else { throw FolderError.unavailable(source.name) }
        let hasAccess = root.startAccessingSecurityScopedResource()
        defer { if hasAccess { root.stopAccessingSecurityScopedResource() } }
        guard (try? root.checkResourceIsReachable()) == true else { throw FolderError.unavailable(source.name) }
        return (root, isStale ? try? root.bookmarkData() : nil)
    }

    /// Permission for a folder the listener has just chosen.
    @concurrent
    static func bookmark(_ url: URL) async throws -> Data {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        return try url.bookmarkData()
    }

    /// Finds the file and waits until its content is on the device.
    @concurrent
    static func prepare(_ location: FolderLocation, in root: URL, willDownload: @Sendable () async -> Void) async throws -> URL {
        let url = location.resolved(in: root)
        try await LocalFile(url: url, scope: root).withAccess {
            guard let values = try? url.resourceValues(forKeys: CloudFile.keys), values.isRegularFile == true else {
                throw FolderError.missingFile(location.name)
            }
            if CloudFile.isRemote(values) {
                await willDownload()
                try await CloudFile.download(url)
            }
        }
        return url
    }

    /// One level: subfolders first, then recordings, both in natural order.
    @concurrent
    static func contents(of folder: FolderLocation, in root: URL) async throws -> [FolderEntry] {
        try await LocalFile(url: root).withAccess { try list(folder, in: root) }
    }

    /// Recordings of the folder, on request with everything below it, in the order in which the folders show them.
    @concurrent
    static func recordings(in folder: FolderLocation, withSubfolders: Bool, root: URL) async throws -> [Track] {
        try await LocalFile(url: root).withAccess {
            var found: [Track] = []
            try walk(folder, in: root) { entries in
                found += try entries.filter { $0.kind != .folder }.flatMap { entry in
                    entry.kind == .media ? [entry.location.track] : try tracks(of: entry.location, in: root)
                }
                return withSubfolders && found.count < limit
            }
            return Array(found.prefix(limit))
        }
    }

    @concurrent
    static func search(_ query: String, below folder: FolderLocation, in root: URL, limit: Int = 300) async throws -> [FolderEntry] {
        try await LocalFile(url: root).withAccess {
            var found: [FolderEntry] = []
            try walk(folder, in: root) { entries in
                found += entries.filter { $0.location.name.localizedStandardContains(query) }
                return found.count < limit
            }
            return Array(found.prefix(limit))
        }
    }

    /// The parts of a CUE sheet whose audio is in the same folder.
    @concurrent
    static func sheet(_ location: FolderLocation, in root: URL) async throws -> [Track] {
        try await LocalFile(url: root).withAccess { try tracks(of: location, in: root) }
    }

    // MARK: Private

    private static func tracks(of location: FolderLocation, in root: URL) throws -> [Track] {
        let sheet = try CueSheet.read(location.resolved(in: root))
        let folder = location.parent
        let names = try list(folder, in: root, hidesSheetAudio: false).filter { $0.kind == .media }.map(\.location.name)
        return sheet.tracks { CueSheet.match($0, in: names).map { folder.child($0).track } }
    }

    /// Goes through subfolders without recursion on the stack. `visit` returns false to stop.
    private static func walk(_ folder: FolderLocation, in root: URL, visit: ([FolderEntry]) throws -> Bool) throws {
        var pending = [folder]
        var isFirst = true
        while let next = pending.popLast() {
            try Task.checkCancellation()
            // An unreadable subfolder is skipped. The chosen folder itself has to be readable.
            let entries: [FolderEntry]
            do { entries = try list(next, in: root) } catch {
                if isFirst { throw error }
                continue
            }
            isFirst = false
            guard try visit(entries) else { return }
            pending += entries.filter { $0.kind == .folder }.map(\.location).reversed()
        }
    }

    private static func list(_ folder: FolderLocation, in root: URL, hidesSheetAudio: Bool = true) throws -> [FolderEntry] {
        let url = folder.resolved(in: root)
        var items: [URL] = []
        var failure: (any Error)?
        var coordination: NSError?
        // Providers fill in a folder that was never opened before the block runs.
        NSFileCoordinator().coordinate(readingItemAt: url, options: .immediatelyAvailableMetadataOnly, error: &coordination) { url in
            do {
                items = try FileManager.default.contentsOfDirectory(at: url, includingPropertiesForKeys: Array(CloudFile.keys))
            } catch { failure = error }
        }
        if let error = coordination ?? failure { throw error }

        var entries = items.compactMap { entry($0, in: folder) }
        if hidesSheetAudio { hideSheetAudio(&entries, in: root) }
        return entries.sorted {
            if ($0.kind == .folder) != ($1.kind == .folder) { return $0.kind == .folder }
            return $0.location.name.localizedStandardCompare($1.location.name) == .orderedAscending
        }
    }

    private static func entry(_ url: URL, in folder: FolderLocation) -> FolderEntry? {
        var name = url.lastPathComponent
        var isPlaceholder = false
        if name.hasPrefix(".") {
            // Older iCloud placeholders look like ".Name.mp3.icloud".
            guard name.hasSuffix(".icloud") else { return nil }
            name = String(name.dropFirst().dropLast(".icloud".count))
            isPlaceholder = true
        }
        let values = try? url.resourceValues(forKeys: CloudFile.keys)
        guard values?.isSymbolicLink != true else { return nil }
        let location = folder.child(name)
        if values?.isDirectory == true {
            return values?.isPackage == true ? nil : FolderEntry(location: location, kind: .folder)
        }
        let file = URL(filePath: "/\(name)")
        guard MediaImport.isMedia(file) || MediaImport.isCueSheet(file) else { return nil }
        return FolderEntry(
            location: location, kind: MediaImport.isCueSheet(file) ? .sheet : .media,
            isRemote: isPlaceholder || values.map(CloudFile.isRemote) ?? false
        )
    }

    /// A sheet that splits one long file stands for it. A sheet that lists separate files adds nothing and is left out.
    private static func hideSheetAudio(_ entries: inout [FolderEntry], in root: URL) {
        let names = entries.filter { $0.kind == .media }.map(\.location.name)
        for entry in entries where entry.kind == .sheet {
            // Opening a sheet that is not on the device would download it just to draw a list.
            guard !entry.isRemote else { continue }
            let sheet = try? CueSheet.read(entry.location.resolved(in: root))
            let parts = Dictionary(grouping: sheet?.entries ?? [], by: \.file)
            let split = Set(parts.filter { $0.value.count > 1 }.keys.compactMap { CueSheet.match($0, in: names) })
            if split.isEmpty {
                entries.removeAll { $0 == entry }
            } else {
                entries.removeAll { $0.kind == .media && split.contains($0.location.name) }
            }
        }
    }
}
