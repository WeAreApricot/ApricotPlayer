import Foundation

enum PlaybackPhase: Equatable, Sendable {
    /// A track may be selected, but no media is open yet.
    case idle
    case loading
    case ready
    case failed
}
