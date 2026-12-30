import Foundation
import Synchronization
@testable import ApricotPlayer

final class MemorySecretStore: SecretStore {
    private let values = Mutex<[String: Data]>([:])

    func read(_ key: String) throws -> Data? { values.withLock { $0[key] } }
    func write(_ data: Data, for key: String) throws { values.withLock { $0[key] = data } }
    func remove(_ key: String) throws { _ = values.withLock { $0.removeValue(forKey: key) } }
}
