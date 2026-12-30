import Foundation

extension Library {
    static let removesFinishedKey = "later.removesFinished"

    /// Called when a recording plays to its end. Quiet, because the next recording may already be speaking.
    func finishedListening(to track: Track, defaults: UserDefaults = .standard) {
        guard defaults.bool(forKey: Self.removesFinishedKey), later.contains(where: { $0.id == track.id }) else { return }
        later.removeAll { $0.id == track.id }
    }
}
