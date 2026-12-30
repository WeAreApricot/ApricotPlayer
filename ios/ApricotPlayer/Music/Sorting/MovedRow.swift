import Foundation

/// A row that changed its place by the listener's command and should keep VoiceOver.
struct MovedRow: Equatable {
    let id: AnyHashable
    /// Tells two moves of the same row apart.
    let number: Int
}
