import Foundation

/// A folder of one test, deleted with it.
final class TemporaryFolder: Sendable {
    let url = URL.temporaryDirectory.appending(path: "ApricotBroadcastTests-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws {
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: url)
    }

    /// Every byte saved in the folder.
    func contents() throws -> Data {
        let files = FileManager.default.enumerator(at: url, includingPropertiesForKeys: [.isRegularFileKey])?.compactMap { $0 as? URL } ?? []
        return try files.filter { try $0.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true }
            .reduce(into: Data()) { $0 += try Data(contentsOf: $1) }
    }
}
