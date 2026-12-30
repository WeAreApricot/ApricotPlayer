import ApricotVault
import Foundation

/// Opens password-protected backups with the desktop's own vault.rs, built by
/// ios/VaultBridge. Nothing here keeps or logs the secret.
enum SyncVault {
    /// Slow on purpose, so keep it off the main actor.
    /// - Parameter secret: The password or the recovery key.
    /// - Returns: The decrypted data, erased from memory when it is released.
    static func open(header: Data, data: Data, secret: String, name: String) throws -> Data {
        var plain: UnsafeMutablePointer<UInt8>?
        var count = 0
        var secret = secret
        let status = secret.withUTF8 { secret in
            header.withUnsafeBytes { header in
                data.withUnsafeBytes { data in
                    apricot_vault_open(
                        header.bindMemory(to: UInt8.self).baseAddress, header.count,
                        data.bindMemory(to: UInt8.self).baseAddress, data.count,
                        secret.baseAddress, secret.count, &plain, &count
                    )
                }
            }
        }
        switch status {
        case APRICOT_VAULT_OK:
            guard let plain else { throw SyncError.damaged(name) }
            return Data(bytesNoCopy: plain, count: count, deallocator: .custom { bytes, count in
                apricot_vault_free(bytes.assumingMemoryBound(to: UInt8.self), count)
            })
        case APRICOT_VAULT_LOCKED:
            throw SyncError.wrongSecret
        default:
            throw SyncError.damaged(name)
        }
    }
}
