import Foundation

struct PhonePlaylist: Codable, Equatable, Sendable {
    var id: UUID
    var name: String
    var tracks: [Track]
}
