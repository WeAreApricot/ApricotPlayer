import Foundation

/// Serialized, atomic storage of the podcast library.
actor PodcastLibraryFile {
    private struct Header: Decodable { var version: Int }

    private let url: URL
    private var savedRevision = 0

    init(url: URL = .applicationSupportDirectory.appending(path: "Podcasts/podcasts.json")) {
        self.url = url
    }

    /// A damaged file is moved aside. Any other failure must block saving, so data is never replaced.
    func load() throws -> PodcastLibrary {
        guard FileManager.default.fileExists(atPath: url.path) else { return PodcastLibrary() }
        guard let data = try? Data(contentsOf: url) else { throw PodcastStorageError.unreadable }
        let decoder = JSONDecoder()
        if let header = try? decoder.decode(Header.self, from: data), header.version > PodcastLibrary.currentVersion {
            throw PodcastStorageError.newerVersion
        }
        if let library = try? decoder.decode(PodcastLibrary.self, from: data) { return library }
        let name = "podcasts-damaged-\(Int(Date.now.timeIntervalSince1970)).json"
        do {
            try FileManager.default.moveItem(at: url, to: url.deletingLastPathComponent().appending(path: name))
        } catch {
            throw PodcastStorageError.unreadable
        }
        throw PodcastStorageError.damaged(name)
    }

    /// Ignores snapshots that arrive after a newer one.
    func save(_ library: PodcastLibrary, revision: Int) throws {
        guard revision > savedRevision else { return }
        let data = try JSONEncoder().encode(library)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        #if os(iOS)
        // Background refresh also runs while the phone is locked.
        try data.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        #else
        try data.write(to: url, options: .atomic)
        #endif
        savedRevision = revision
    }
}
