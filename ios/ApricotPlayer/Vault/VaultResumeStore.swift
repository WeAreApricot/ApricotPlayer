import Foundation

/// Unfinished downloads that can continue, also after a relaunch.
struct VaultResumeStore: Sendable {
    struct Entry: Codable, Sendable {
        var title: VaultTitle
        var data: Data
        var received: Int64
        var expected: Int64
    }

    var folder = URL.applicationSupportDirectory.appending(path: "VaultDownloads", directoryHint: .isDirectory)

    func entries() -> [Entry] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        return files.compactMap { file in
            (try? Data(contentsOf: file)).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
        }
    }

    func entry(for title: VaultTitle) -> Entry? {
        (try? Data(contentsOf: file(for: title))).flatMap { try? JSONDecoder().decode(Entry.self, from: $0) }
    }

    func save(_ entry: Entry) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        // The partial file stays on this device, so a backup of this data would be useless.
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        var folder = folder
        try folder.setResourceValues(values)
        try JSONEncoder().encode(entry).write(to: file(for: entry.title), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func remove(_ title: VaultTitle) { try? FileManager.default.removeItem(at: file(for: title)) }
    func removeAll() { try? FileManager.default.removeItem(at: folder) }

    private func file(for title: VaultTitle) -> URL { folder.appending(path: "title-\(title.number).json") }
}
