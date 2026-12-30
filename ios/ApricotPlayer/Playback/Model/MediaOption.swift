import Foundation

/// An audio or subtitle choice inside the current media.
struct MediaOption: Identifiable, Equatable, Sendable {
    let id: Int
    let name: String
}
