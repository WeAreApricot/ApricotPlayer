import Foundation

/// Where logins and private addresses are kept.
protocol SecretStore: Sendable {
    /// The saved value, or `nil` when there is none. Throws when the store
    /// cannot be read now, so a missing value is never confused with a locked one.
    func read(_ key: String) throws -> Data?
    func write(_ data: Data, for key: String) throws
    func remove(_ key: String) throws
}
