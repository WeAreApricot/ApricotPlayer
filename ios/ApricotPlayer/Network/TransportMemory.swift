import Foundation
import Synchronization

/// Remembers which public servers offer only HTTP, so HTTPS is tried first
/// once and later starts have no delay. It holds names of servers only, never
/// an address, and nothing about sources with a login.
final class TransportMemory: Sendable {
    enum Connection: String, Codable, Sendable { case secure, plain }

    private struct Entry: Codable {
        var connection: Connection
        var date: Date
    }

    static let shared = TransportMemory(file: .applicationSupportDirectory.appending(path: "connections.json"))
    private static let maximumCount = 500
    /// A server may get HTTPS later, so an old answer is checked again.
    private static let lifetime: TimeInterval = 30 * 24 * 3600

    private let file: URL?
    private let entries: Mutex<[String: Entry]>

    init(file: URL?) {
        self.file = file
        let saved = file.flatMap { try? Data(contentsOf: $0) }.flatMap { try? JSONDecoder().decode([String: Entry].self, from: $0) }
        entries = Mutex(saved ?? [:])
    }

    func connection(to url: URL) -> Connection? {
        entries.withLock { $0[url.authority] }.flatMap { Date.now.timeIntervalSince($0.date) < Self.lifetime ? $0.connection : nil }
    }

    func remember(_ connection: Connection, for url: URL) {
        guard self.connection(to: url) != connection else { return }
        change { entries in
            entries[url.authority] = Entry(connection: connection, date: .now)
            if entries.count > Self.maximumCount, let oldest = entries.min(by: { $0.value.date < $1.value.date })?.key { entries[oldest] = nil }
        }
    }

    func forget(_ url: URL) {
        guard connection(to: url) != nil else { return }
        change { $0[url.authority] = nil }
    }

    func removeAll() { change { $0 = [:] } }

    /// The address to open without trying anything: HTTPS, unless the server is
    /// known to offer only HTTP.
    func preferred(_ url: URL) -> URL {
        guard let secure = url.secureVariant, connection(to: url) != .plain else { return url }
        return secure
    }

    /// Does the work over HTTPS first and over HTTP when that fails.
    func secureFirst<Value: Sendable>(
        _ url: URL, isolation: isolated (any Actor)? = #isolation, work: (URL) async throws -> Value
    ) async throws -> Value {
        guard let secure = url.secureVariant else { return try await work(url) }
        if connection(to: url) != .plain {
            do {
                let value = try await work(secure)
                remember(.secure, for: url)
                return value
            } catch {
                try Task.checkCancellation()
            }
        }
        let value = try await work(url)
        remember(.plain, for: url)
        return value
    }

    private func change(_ edit: (inout [String: Entry]) -> Void) {
        entries.withLock { entries in
            edit(&entries)
            guard let file, let data = try? JSONEncoder().encode(entries) else { return }
            try? FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            // Losing this file only means trying HTTPS again.
            try? data.write(to: file, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        }
    }
}
