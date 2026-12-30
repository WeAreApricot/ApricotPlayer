import Foundation

/// Atomic storage for the queue. An actor keeps writes in order and away from the main thread.
actor PlaybackSessionStore {
    private struct Envelope: Codable {
        var version: Int
        var queue: PlaybackQueue
    }

    private static let version = 1
    private let fileURL: URL
    private var lastRevision = 0

    init(fileURL: URL = URL.applicationSupportDirectory.appending(path: "Playback/queue.json")) {
        self.fileURL = fileURL
    }

    /// Reads the saved queue. An unreadable or newer file is set aside, never overwritten.
    nonisolated func load() -> PlaybackQueue? {
        guard let data = try? Data(contentsOf: fileURL) else { return nil }
        if let envelope = try? JSONDecoder().decode(Envelope.self, from: data), envelope.version == Self.version {
            return envelope.queue
        }
        let stamp = Int(Date.now.timeIntervalSince1970)
        let backup = fileURL.deletingPathExtension().appendingPathExtension("unreadable-\(stamp).json")
        try? FileManager.default.moveItem(at: fileURL, to: backup)
        return nil
    }

    /// Writes the queue unless a newer revision has already been saved.
    func save(_ queue: PlaybackQueue, revision: Int) throws {
        guard revision > lastRevision else { return }
        try FileManager.default.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        let data = try JSONEncoder().encode(Envelope(version: Self.version, queue: queue.persistable))
        try data.write(to: fileURL, options: .atomic)
        lastRevision = revision
    }
}
