import Foundation

/// Owns every file of the download manager.
struct DownloadFiles: Sendable {
    private struct Archive: Codable {
        var version: Int
        var records: [DownloadRecord]
    }

    private static let version = 1

    let root: URL
    private var recordsURL: URL { root.appending(path: "records.json") }
    private var setAsideURL: URL { root.appending(path: "records-unreadable.json") }
    private var mediaDirectory: URL { root.appending(path: "Media", directoryHint: .isDirectory) }
    private var resumeDirectory: URL { root.appending(path: "Resume", directoryHint: .isDirectory) }

    // MARK: Records

    func load() -> DownloadLoadResult {
        guard FileManager.default.fileExists(atPath: recordsURL.path) else { return .records([]) }
        guard let data = try? Data(contentsOf: recordsURL) else { return .unreadable }
        if let archive = try? JSONDecoder().decode(Archive.self, from: data), archive.version == Self.version {
            return .records(archive.records)
        }
        let destination = hasSetAsideRecords
            ? root.appending(path: "records-unreadable-\(UUID().uuidString).json") : setAsideURL
        do {
            try FileManager.default.moveItem(at: recordsURL, to: destination)
            return .setAside
        } catch {
            return .unreadable
        }
    }

    func save(_ records: [DownloadRecord]) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Archive(version: Self.version, records: records))
        try data.write(to: recordsURL, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    var hasSetAsideRecords: Bool { FileManager.default.fileExists(atPath: setAsideURL.path) }

    // MARK: Media

    /// Must finish before the URL session delegate returns, because the system then deletes `temporary`.
    func stage(_ temporary: URL, token: UUID, mimeType: String?, source: URL?) throws -> URL {
        let suffix = switch DownloadFileType(header: try Self.header(of: temporary), mimeType: mimeType, url: source) {
        case .media(let fileExtension): fileExtension
        case .hlsPlaylist: "m3u8"
        case .notMedia: "invalid"
        }
        try createExcludedDirectory(mediaDirectory)
        let destination = mediaDirectory.appending(path: "\(token.uuidString).\(suffix)")
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.moveItem(at: temporary, to: destination)
        return destination
    }

    func stagedFile(for token: UUID) -> URL? {
        mediaFiles().first { $0.deletingPathExtension().lastPathComponent == token.uuidString }
    }

    func url(for record: DownloadRecord) -> URL? {
        let url: URL? = if let assetPath = record.assetPath {
            URL.homeDirectory.appending(path: assetPath)
        } else if let fileName = record.fileName {
            mediaDirectory.appending(path: fileName)
        } else {
            nil
        }
        guard let url, FileManager.default.fileExists(atPath: url.path) else { return nil }
        return url
    }

    func removeMedia(of record: DownloadRecord) throws {
        removeResumeData(for: record.id)
        if let token = record.token, let staged = stagedFile(for: token) {
            try FileManager.default.removeItem(at: staged)
        }
        if let url = url(for: record) { try FileManager.default.removeItem(at: url) }
    }

    func removeStagedFile(for token: UUID) {
        if let file = stagedFile(for: token) { try? FileManager.default.removeItem(at: file) }
    }

    /// Deletes files left behind when the app ended between saving the list and deleting a file.
    func removeOrphans(keeping records: [DownloadRecord]) {
        guard hasSetAsideRecords == false else { return }
        let tokens = Set(records.compactMap { $0.token?.uuidString })
        let names = Set(records.compactMap(\.fileName))
        for file in mediaFiles() where names.contains(file.lastPathComponent) == false
            && tokens.contains(file.deletingPathExtension().lastPathComponent) == false {
            try? FileManager.default.removeItem(at: file)
        }
    }

    /// Path of a system-managed HLS package relative to the home directory.
    static func homeRelativePath(of url: URL, home: URL = .homeDirectory) -> String? {
        func canonical(_ url: URL) -> String {
            let path = url.standardizedFileURL.path(percentEncoded: false)
            return path.hasPrefix("/private/") ? String(path.dropFirst("/private".count)) : path
        }
        let base = canonical(home)
        let prefix = base.hasSuffix("/") ? base : base + "/"
        let path = canonical(url)
        return path.hasPrefix(prefix) ? String(path.dropFirst(prefix.count)) : nil
    }

    // MARK: Resume data

    func saveResumeData(_ data: Data, for id: UUID) {
        // Losing resume data only means that the next attempt starts from the beginning.
        try? createExcludedDirectory(resumeDirectory)
        try? data.write(to: resumeURL(for: id), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    /// Resume data is used once, so damaged data cannot block every later attempt.
    func takeResumeData(for id: UUID) -> Data? {
        let data = try? Data(contentsOf: resumeURL(for: id))
        removeResumeData(for: id)
        return data
    }

    func removeResumeData(for id: UUID) {
        try? FileManager.default.removeItem(at: resumeURL(for: id))
    }

    // MARK: Storage

    func availableCapacity() -> Int64? {
        let keys: Set<URLResourceKey> = [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey]
        guard let values = try? URL.homeDirectory.resourceValues(forKeys: keys) else { return nil }
        if let important = values.volumeAvailableCapacityForImportantUsage, important > 0 { return important }
        return values.volumeAvailableCapacity.map(Int64.init)
    }

    /// HLS packages are directories, so their contents have to be added up.
    static func size(of url: URL) -> Int64 {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .fileSizeKey]
        guard let values = try? url.resourceValues(forKeys: keys) else { return 0 }
        guard values.isDirectory == true else { return Int64(values.fileSize ?? 0) }
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: Array(keys))
        var total: Int64 = 0
        while let file = files?.nextObject() as? URL {
            total += Int64((try? file.resourceValues(forKeys: keys))?.fileSize ?? 0)
        }
        return total
    }

    static func header(of url: URL) throws -> Data {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        return try handle.read(upToCount: DownloadFileType.headerLength) ?? Data()
    }

    private func resumeURL(for id: UUID) -> URL { resumeDirectory.appending(path: id.uuidString) }

    private func mediaFiles() -> [URL] {
        (try? FileManager.default.contentsOfDirectory(at: mediaDirectory, includingPropertiesForKeys: nil)) ?? []
    }

    /// Content that can be downloaded again does not belong in the device backup.
    private func createExcludedDirectory(_ directory: URL) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var directory = directory
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try directory.setResourceValues(values)
    }
}
