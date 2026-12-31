import Foundation

/// A song a station said it played.
struct Song: Codable, Equatable, Identifiable, Sendable {
    var id = UUID().uuidString
    var title: String
    var date: Date
    /// The station; one with a login is only referred to.
    var station: Track
}
