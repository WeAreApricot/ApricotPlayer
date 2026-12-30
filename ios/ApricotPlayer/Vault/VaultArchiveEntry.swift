import Foundation

struct VaultArchiveEntry: Equatable, Codable, Sendable {
    var name: String
    var flags: UInt16
    var method: UInt16
    var crc: UInt32
    var compressedSize: UInt64
    var size: UInt64
    var headerOffset: UInt64
    var externalAttributes: UInt32

    var isFolder: Bool { name.hasSuffix("/") }
    var isEncrypted: Bool { flags & 1 != 0 }
    var isLink: Bool { (externalAttributes >> 16) & 0o170000 == 0o120000 }

    /// Refuses packages that could write outside their folder or fill the device.
    static func validate(_ entries: [VaultArchiveEntry]) throws {
        guard entries.count <= VaultLimits.entries else { throw VaultError.unsafePackage }
        var seen = Set<String>()
        var total: UInt64 = 0
        for entry in entries {
            let path = entry.name.replacing("\\", with: "/")
            let parts = path.split(separator: "/")
            guard parts.isEmpty == false,
                  path.hasPrefix("/") == false,
                  path.contains("\0") == false,
                  parts.contains("..") == false,
                  parts[0].contains(":") == false,
                  seen.insert(parts.joined(separator: "/").lowercased()).inserted,
                  entry.isEncrypted == false,
                  entry.isLink == false else { throw VaultError.unsafePackage }
            let (sum, overflow) = total.addingReportingOverflow(entry.size)
            guard overflow == false, sum <= VaultLimits.extracted else { throw VaultError.unsafePackage }
            total = sum
            if entry.size > 1024 * 1024 {
                guard entry.compressedSize > 0, entry.size / entry.compressedSize <= 1000 else {
                    throw VaultError.unsafePackage
                }
            }
        }
    }
}
