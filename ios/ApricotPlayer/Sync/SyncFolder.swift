import Foundation

/// The desktop data folder in Files. All calls block, so keep them off the
/// main actor.
struct SyncFolder: Sendable {
    static let markerName = "apricotplayer-ios.json"

    /// Recognizes this copy of the folder, so an old or different copy is
    /// never mistaken for a list of deletions.
    struct Marker: Codable, Equatable, Sendable {
        var version = 1
        var pair: UUID
        var generation: UUID
    }

    struct Contents: Sendable {
        var files: [SyncCategory: Data] = [:]
        var markerData: Data?
        var marker: Marker?
    }

    let url: URL

    /// Opens the access the user gave in the Files picker.
    func access<Result>(_ work: () throws -> Result) throws -> Result {
        let isScoped = url.startAccessingSecurityScopedResource()
        defer { if isScoped { url.stopAccessingSecurityScopedResource() } }
        guard (try? url.checkResourceIsReachable()) == true else { throw SyncError.folderUnavailable }
        return try work()
    }

    func read() throws -> Contents {
        var result = Contents()
        for category in SyncCategory.allCases {
            result.files[category] = try data(category.fileName)
        }
        result.markerData = try data(Self.markerName)
        // A marker that cannot be read is no marker: both sides are only added to.
        result.marker = result.markerData.flatMap { try? JSONDecoder().decode(Marker.self, from: $0) }
        if let marker = result.marker, marker.version != 1 { throw SyncError.newerFormat }
        return result
    }

    /// nil when the file does not exist.
    func data(_ name: String) throws -> Data? {
        try Self.read(url.appending(path: name, directoryHint: .notDirectory), limit: DesktopData.sizeLimit)
    }

    static func read(_ file: URL, limit: Int) throws -> Data? {
        let name = file.lastPathComponent
        var coordination: NSError?
        var result: Result<Data?, any Error> = .failure(SyncError.unreadable(name))
        NSFileCoordinator().coordinate(readingItemAt: file, error: &coordination) { file in
            result = Result {
                let values = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
                guard values.isRegularFile == true else { throw SyncError.unreadable(name) }
                guard values.fileSize ?? 0 <= limit else { throw SyncError.tooLarge(name) }
                return try Data(contentsOf: file)
            }
        }
        do {
            if let coordination { throw coordination }
            return try result.get()
        } catch let error as SyncError {
            throw error
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return nil
        } catch {
            throw SyncError.unreadable(name)
        }
    }

    /// Replaces all files or none. Each must still be as it was when read.
    func replace(_ files: [SyncFileChange]) throws {
        for file in files where try data(file.name) != file.before { throw SyncError.changed }
        var done: [SyncFileChange] = []
        do {
            for file in files {
                try write(file.after, to: file.name, replacing: file.before)
                done.append(file)
            }
        } catch {
            // Never undo a change another writer made after our write.
            for file in done.reversed() {
                try? write(file.before, to: file.name, replacing: file.after)
            }
            throw (error as? SyncError) ?? .writeFailed
        }
    }

    private func write(_ data: Data?, to name: String, replacing expected: Data?) throws {
        let file = url.appending(path: name, directoryHint: .notDirectory)
        var coordination: NSError?
        var result: Result<Void, any Error> = .failure(SyncError.writeFailed)
        NSFileCoordinator().coordinate(
            writingItemAt: file, options: data == nil ? .forDeleting : .forReplacing, error: &coordination
        ) { file in
            result = Result {
                // Check under the same coordination as the replacement.
                if let expected {
                    let values = try file.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey, .isSymbolicLinkKey])
                    guard values.isRegularFile == true, values.isSymbolicLink != true,
                          values.fileSize == expected.count,
                          try Data(contentsOf: file) == expected else { throw SyncError.changed }
                } else if FileManager.default.fileExists(atPath: file.path(percentEncoded: false)) {
                    throw SyncError.changed
                }
                if let data { try data.write(to: file, options: .atomic) } else {
                    try FileManager.default.removeItem(at: file)
                }
            }
        }
        if let coordination { throw coordination }
        try result.get()
    }
}
