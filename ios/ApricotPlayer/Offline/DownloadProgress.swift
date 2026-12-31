import Foundation

struct DownloadProgress: Equatable, Sendable {
    var fraction: Double?
    var received: Int64?
    var expected: Int64?

    init(received: Int64, expected: Int64) {
        self.received = received
        guard expected > 0 else { return }
        self.expected = expected
        fraction = min(max(Double(received) / Double(expected), 0), 1)
    }

    /// HLS reports a share of the asset, without a byte count.
    init(fraction: Double) {
        self.fraction = min(max(fraction, 0), 1)
    }
}
