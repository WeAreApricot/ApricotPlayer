import Foundation

/// A download that stopped in the middle and can go on from there.
struct VaultInterruption: Error {
    /// Made by the system. It can name a signed address, so it is never logged or shared.
    let resumeData: Data
    let reason: any Error
    /// False when the server never answered this attempt.
    var hasAnswer = true
}
