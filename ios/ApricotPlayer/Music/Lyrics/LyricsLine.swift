import Foundation

struct LyricsLine: Identifiable, Hashable, Sendable {
    let id: Int
    /// `nil` for lyrics without times.
    let seconds: Double?
    let text: String
}
