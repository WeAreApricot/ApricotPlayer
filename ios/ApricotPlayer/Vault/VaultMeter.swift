import Foundation

/// Follows requests that AudioVault may count toward its daily limit.
typealias VaultMeter = @Sendable (VaultMeterEvent) async throws -> Void

enum VaultMeterEvent: Sendable {
    /// Before a request. Throwing stops it.
    case sending(UUID)
    /// The request never reached a file, so it does not count.
    case returned(UUID)
}
