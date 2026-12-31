import Foundation

/// Measures a tempo from taps. Times are in seconds.
struct TempoTap: Equatable, Sendable {
    private static let longestPause = 3.0
    private static let remembered = 17
    private var taps: [Double] = []

    var count: Int { taps.count }

    /// A long pause starts a new measurement.
    mutating func tap(at time: Double) {
        if let last = taps.last, time - last > Self.longestPause || time <= last { taps = [] }
        taps.append(time)
        if taps.count > Self.remembered { taps.removeFirst() }
    }

    /// Known from the fourth tap on. A missed or doubled tap does not count.
    var bpm: Double? {
        guard taps.count >= 4 else { return nil }
        let intervals = zip(taps.dropFirst(), taps).map { $0 - $1 }
        let median = intervals.sorted()[intervals.count / 2]
        let regular = intervals.filter { abs($0 - median) <= median * 0.3 }
        guard !regular.isEmpty, median > 0 else { return nil }
        return 60 * Double(regular.count) / regular.reduce(0, +)
    }
}
