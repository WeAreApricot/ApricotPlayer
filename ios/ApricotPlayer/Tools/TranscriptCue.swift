import Foundation

struct TranscriptCue: Identifiable, Equatable, Hashable, Sendable {
    let id: Int
    let start: Double
    let end: Double
    let text: String
}
