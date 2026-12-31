import Foundation

struct IPTVSavedGuide: Codable, Sendable {
    var date: Date
    var guide: ProgrammeGuide
}
