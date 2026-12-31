import Foundation

/// An `.apricot` backup, as written by `encode` in
/// rust/crates/apricot-sync/src/engine.rs. Encrypted ones open with `SyncVault`.
enum DesktopArchive {
    private struct Envelope: Decodable {
        let version: Int
        let header: JSONValue?
        let data: String
    }

    /// Throws `SyncError.encryptedArchive` when a secret is needed but missing.
    static func read(_ data: Data, name: String, secret: String? = nil) throws -> DesktopData {
        guard data.count <= DesktopData.sizeLimit * 2 else { throw SyncError.tooLarge(name) }
        guard let envelope = try? JSONDecoder().decode(Envelope.self, from: data) else {
            throw SyncError.damaged(name)
        }
        guard envelope.version == 1 else { throw SyncError.newerFormat }
        guard let content = Data(base64Encoded: envelope.data) else { throw SyncError.damaged(name) }
        let bytes = if let header = envelope.header, header != .null {
            try decrypt(content, header: header, name: name, secret: secret)
        } else {
            content
        }
        guard let cloud = try? JSONDecoder().decode(JSONValue.self, from: bytes),
              let categories = cloud["data"]?.fields else { throw SyncError.damaged(name) }

        var result = DesktopData()
        for category in SyncCategory.allCases {
            guard let records = categories[category.rawValue]?.fields else { continue }
            // A record without a value was deleted on the desktop.
            let values = records.compactMapValues { $0["value"] == .null ? nil : $0["value"] }
            if category == .positions {
                try result.insert(.object(values), for: category)
            } else {
                let rows = values.sorted { $0.key < $1.key }.map(\.value)
                try result.insert(.array(Self.sorted(rows, category)), for: category)
            }
        }
        return result
    }

    private static func decrypt(_ data: Data, header: JSONValue, name: String, secret: String?) throws -> Data {
        // Told before the user types a secret that could not help.
        if let version = header["version"], version != .integer(1) { throw SyncError.newerFormat }
        guard let secret else { throw SyncError.encryptedArchive }
        return try SyncVault.open(header: JSONEncoder().encode(header), data: data, secret: secret, name: name)
    }

    private static func sorted(_ rows: [JSONValue], _ category: SyncCategory) -> [JSONValue] {
        func time(_ row: JSONValue, _ key: String) -> Double { row[key]?.seconds ?? 0 }
        return switch category {
        case .history: rows.sorted { time($0, "timestamp") > time($1, "timestamp") }
        case .later: rows.sorted { time($0, "apricot_saved_ms") < time($1, "apricot_saved_ms") }
        default: rows
        }
    }
}
