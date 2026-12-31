import CryptoKit
import Foundation

/// Lists of episodes and recordings that were already played, so listening again needs no new request to AudioVault.
/// Everything here can disappear at any time.
struct VaultCache: Sendable {
    let root: URL

    init(root: URL = URL.cachesDirectory.appending(path: "AudioVault", directoryHint: .isDirectory)) { self.root = root }

    private static let partialPrefix = ".partial-"
    private static let partExtension = "part"
    private static let packageLifetime: TimeInterval = 24 * 60 * 60

    private func folder(_ number: VaultTitle.ID) -> URL { root.appending(path: number, directoryHint: .isDirectory) }

    // MARK: Lists

    /// A list older than a day is still good for listening, but new episodes may have come.
    func package(_ number: VaultTitle.ID) -> (list: VaultPackage, isFresh: Bool)? {
        let file = folder(number).appending(path: "package.json")
        guard let date = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate,
              let data = try? Data(contentsOf: file), let list = try? JSONDecoder().decode(VaultPackage.self, from: data) else { return nil }
        return (list, abs(date.timeIntervalSinceNow) < Self.packageLifetime)
    }

    func save(_ package: VaultPackage) {
        try? FileManager.default.createDirectory(at: folder(package.number), withIntermediateDirectories: true)
        try? JSONEncoder().encode(package).write(to: folder(package.number).appending(path: "package.json"), options: .atomic)
    }

    func forgetPackage(_ number: VaultTitle.ID) {
        try? FileManager.default.removeItem(at: folder(number).appending(path: "package.json"))
    }

    // MARK: Recordings

    func recording(_ part: VaultPart) -> URL? {
        let name = Self.name(part)
        let files = (try? FileManager.default.contentsOfDirectory(at: folder(part.number), includingPropertiesForKeys: nil)) ?? []
        guard var file = files.first(where: { $0.deletingPathExtension().lastPathComponent == name && $0.pathExtension != Self.partExtension }) else { return nil }
        // The oldest recordings go first when space runs out.
        var values = URLResourceValues()
        values.contentModificationDate = .now
        try? file.setResourceValues(values)
        return file
    }

    func newPartial() -> URL { root.appending(path: Self.partialPrefix + UUID().uuidString) }

    func keep(_ file: URL, as part: VaultPart, fileExtension: String) {
        let target = folder(part.number).appending(path: "\(Self.name(part)).\(fileExtension)")
        try? FileManager.default.createDirectory(at: folder(part.number), withIntermediateDirectories: true)
        try? FileManager.default.removeItem(at: target)
        try? FileManager.default.moveItem(at: file, to: target)
        trim(keeping: target)
    }

    /// Keeps an unfinished film and the list of its pieces.
    func keep(_ file: URL, as part: VaultPart, partial: VaultSpool.Partial) {
        keep(file, as: part, fileExtension: Self.partExtension)
        try? JSONEncoder().encode(partial).write(to: partialInfo(part), options: .atomic)
    }

    /// Hands an unfinished film to a new spool, which returns it when it is still unfinished.
    func takePartial(_ part: VaultPart) -> (file: URL, partial: VaultSpool.Partial)? {
        let info = partialInfo(part)
        guard let data = try? Data(contentsOf: info) else { return nil }
        try? FileManager.default.removeItem(at: info)
        let file = newPartial()
        guard let partial = try? JSONDecoder().decode(VaultSpool.Partial.self, from: data),
              (try? FileManager.default.moveItem(at: info.deletingPathExtension(), to: file)) != nil else { return nil }
        return (file, partial)
    }

    private func partialInfo(_ part: VaultPart) -> URL {
        folder(part.number).appending(path: "\(Self.name(part)).\(Self.partExtension).json")
    }

    func removePartial() {
        let items = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil)) ?? []
        for item in items where item.lastPathComponent.hasPrefix(Self.partialPrefix) { try? FileManager.default.removeItem(at: item) }
    }

    private func trim(keeping newest: URL) {
        let keys: Set<URLResourceKey> = [.contentModificationDateKey, .fileSizeKey]
        let folders = (try? FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: nil, options: .skipsHiddenFiles)) ?? []
        let files = folders
            .flatMap { (try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: Array(keys))) ?? [] }
            .filter { $0.pathExtension != "json" && $0.lastPathComponent != newest.lastPathComponent }
            .compactMap { file -> (file: URL, date: Date, size: Int64)? in
                guard let values = try? file.resourceValues(forKeys: keys) else { return nil }
                return (file, values.contentModificationDate ?? .distantPast, Int64(values.fileSize ?? 0))
            }
            .sorted { $0.date > $1.date }
        var total = Int64((try? newest.resourceValues(forKeys: keys).fileSize) ?? 0)
        for item in files {
            total += item.size
            if total > VaultLimits.listeningCache { try? FileManager.default.removeItem(at: item.file) }
        }
    }

    /// Names from a package never become names on disk.
    private static func name(_ part: VaultPart) -> String {
        SHA256.hash(data: Data(part.trackID.utf8)).prefix(16).map { String(format: "%02x", $0) }.joined()
    }
}
