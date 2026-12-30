import Foundation

struct Playlist: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name: String
    var tracks: [Track] = []
}
