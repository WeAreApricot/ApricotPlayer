import Foundation

/// The overlap of two items that follow each other.
enum Crossfade {
    /// Shorter overlaps sound like a click, so the items then follow each other without one.
    static let shortest = 0.5

    /// Equal power keeps the loudness of two different recordings steady.
    static func gains(at progress: Double) -> (outgoing: Float, incoming: Float) {
        let angle = min(max(progress, 0), 1) * .pi / 2
        return (Float(cos(angle)), Float(sin(angle)))
    }

    /// Seconds of overlap. Neither item spends more than half of its length in one fade. Nil means no overlap.
    static func length(wanted: Double, outgoing: Double, incoming: Double) -> Double? {
        let length = min(wanted, outgoing / 2, incoming / 2)
        return length >= shortest ? length : nil
    }
}
