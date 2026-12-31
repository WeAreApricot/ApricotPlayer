import CryptoKit
import Foundation

/// Files with provider addresses. They are encrypted with a key that stays in
/// this iPhone's Keychain and are left out of backups.
struct SealedFiles: Sendable {
    private static let keyName = "sealed-files-key"

    let directory: URL
    let secrets: any SecretStore

    func read<Value: Decodable>(_ type: Value.Type, from name: String) throws -> Value? {
        let url = directory.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)), let key = try key(creating: false) else { return nil }
        let box = try AES.GCM.SealedBox(combined: Data(contentsOf: url))
        return try PropertyListDecoder().decode(type, from: AES.GCM.open(box, using: key, authenticating: Data(name.utf8)))
    }

    func write(_ value: some Encodable, to name: String) throws {
        guard let key = try key(creating: true) else { throw SecretStoreError.unavailable }
        var url = directory.appending(path: name)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let encoder = PropertyListEncoder()
        encoder.outputFormat = .binary
        guard let sealed = try AES.GCM.seal(encoder.encode(value), using: key, authenticating: Data(name.utf8)).combined else {
            throw SecretStoreError.unavailable
        }
        try sealed.write(to: url, options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    func remove(_ name: String) throws {
        let url = directory.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: url)
    }

    private func key(creating: Bool) throws -> SymmetricKey? {
        if let data = try secrets.read(Self.keyName) { return SymmetricKey(data: data) }
        guard creating else { return nil }
        let key = SymmetricKey(size: .bits256)
        try secrets.write(key.withUnsafeBytes { Data($0) }, for: Self.keyName)
        return key
    }
}
