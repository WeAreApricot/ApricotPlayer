import Foundation

/// The last good catalog and guide of each source, encrypted.
///
/// Links are also kept in small parts, so opening one saved channel does not
/// have to read a catalog with a hundred thousand of them.
struct IPTVVault: Sendable {
    private static let parts = 64

    let files: SealedFiles

    init(directory: URL, secrets: any SecretStore) {
        files = SealedFiles(directory: directory.appending(path: "IPTV", directoryHint: .isDirectory), secrets: secrets)
    }

    @concurrent
    func catalog(of source: String) async -> IPTVCatalog? {
        try? files.read(IPTVCatalog.self, from: "\(source)/catalog")
    }

    @concurrent
    func save(_ catalog: IPTVCatalog, of source: IPTVSource) async throws {
        if source.kind != .xtream {
            var parts = [[String: String]](repeating: [:], count: Self.parts)
            for channel in catalog.channels {
                let digest = BroadcastReference.digest(channel.id)
                parts[Self.part(of: digest)][digest] = channel.link
            }
            for (index, links) in parts.enumerated() { try files.write(links, to: "\(source.id)/links-\(index)") }
        }
        try files.write(catalog, to: "\(source.id)/catalog")
    }

    @concurrent
    func guide(of source: String) async -> IPTVSavedGuide? {
        try? files.read(IPTVSavedGuide.self, from: "\(source)/guide")
    }

    @concurrent
    func save(_ guide: IPTVSavedGuide, of source: String) async throws {
        try files.write(guide, to: "\(source)/guide")
    }

    func link(source: String, digest: String) -> String? {
        try? files.read([String: String].self, from: "\(source)/links-\(Self.part(of: digest))")?[digest]
    }

    func remove(_ source: String) throws {
        try files.remove(source)
    }

    /// Content of a source that was removed while it was still being saved.
    func removeAll(except sources: Set<String>) {
        let folders = (try? FileManager.default.contentsOfDirectory(at: files.directory, includingPropertiesForKeys: nil)) ?? []
        for folder in folders where !sources.contains(folder.lastPathComponent) { try? FileManager.default.removeItem(at: folder) }
    }

    private static func part(of digest: String) -> Int {
        (Int(digest.prefix(2), radix: 16) ?? 0) % parts
    }
}
