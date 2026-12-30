import Foundation

struct Bookmark: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var track: Track
    var seconds: Double
    var name: String
}
