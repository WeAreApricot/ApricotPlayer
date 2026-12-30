import Foundation

struct PhoneBookmark: Codable, Equatable, Sendable {
    var id: UUID
    var track: Track
    var seconds: Double
    var name: String
}
