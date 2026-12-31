import Foundation

/// The player's own volume. Percent follow hearing, as in the desktop app, so half sounds about half as loud.
enum PlaybackVolume {
    static func gain(percent: Int) -> Float {
        let share = Float(min(max(percent, 0), 100)) / 100
        return share * share * share
    }

    static func text(_ percent: Int) -> String {
        (Double(percent) / 100).formatted(.percent.precision(.fractionLength(0)))
    }
}
