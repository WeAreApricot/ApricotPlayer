import Foundation

/// What a row adds in a list sorted by tempo.
struct TrackRowTempo {
    /// `nil` when the tempo is not known.
    let text: String?
    let correct: () -> Void
    /// Runs after a screen where the tempo could have been changed.
    let reload: () -> Void
}
