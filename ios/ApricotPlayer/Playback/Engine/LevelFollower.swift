import Foundation

/// Slowly raises quiet passages and lowers loud ones. Only arithmetic, for the audio thread.
struct LevelFollower {
    /// The average level that every passage approaches, about -18 dB.
    private static let targetPower = 0.0158
    /// Below about -50 dB there is only background noise, which must not be raised.
    private static let quietestPower = 0.00001
    /// The lowest gain still brings a full-scale passage to the target.
    private static let gains = 0.125...5.6

    private(set) var gain = 1.0
    private var power: Double?

    /// - Parameters:
    ///   - measured: Mean square of the new samples.
    ///   - seconds: Their length.
    mutating func follow(_ measured: Double, seconds: Double) {
        guard measured.isFinite, measured > Self.quietestPower else { return }
        // Loud passages are caught quickly. The return is slow, so pauses between words stay natural.
        let known = power ?? measured
        let part = min(seconds / (measured > known ? 0.15 : 1.5), 1)
        let next = known + (measured - known) * part
        power = next
        let wanted = min(max((Self.targetPower / next).squareRoot(), Self.gains.lowerBound), Self.gains.upperBound)
        gain += (wanted - gain) * min(seconds / 0.1, 1)
    }

    /// Returns to the original level after the setting is turned off.
    mutating func release(seconds: Double) {
        power = nil
        gain += (1 - gain) * min(seconds / 0.05, 1)
        if abs(gain - 1) < 0.0005 { gain = 1 }
    }
}
