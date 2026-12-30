import Foundation

/// A small JSON file. Data that cannot be read is kept aside, never overwritten.
struct StoredFile<Value: Codable> {
    enum Content {
        case missing
        case value(Value)
        /// The file was damaged and is now next to the original name.
        case damaged
        /// The file is there but cannot be read now; saving would lose it.
        case unavailable
    }

    let url: URL

    func load() -> Content {
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return .missing }
        guard let data = try? Data(contentsOf: url) else { return .unavailable }
        if let value = try? JSONDecoder().decode(Value.self, from: data) { return .value(value) }
        let aside = url.appendingPathExtension("unreadable-\(Int(Date.now.timeIntervalSince1970))")
        do {
            try FileManager.default.moveItem(at: url, to: aside)
            return .damaged
        } catch {
            return .unavailable
        }
    }

    func save(_ value: Value) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try JSONEncoder().encode(value).write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }
}
