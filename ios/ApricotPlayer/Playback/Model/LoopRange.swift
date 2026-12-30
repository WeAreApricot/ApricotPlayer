import Foundation

/// A–B repeat. It becomes active when both ends are set.
struct LoopRange: Equatable, Sendable {
    var start: Double?
    var end: Double?

    var active: ClosedRange<Double>? {
        guard let start, let end, end > start else { return nil }
        return start...end
    }
}
