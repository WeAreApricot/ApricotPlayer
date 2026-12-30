import Foundation

/// Embedded tags that group files in the library.
struct MediaTags: Codable, Hashable, Sendable {
    var artist: String?
    var album: String?
    var albumArtist: String?
    var genre: String?
    var disc: Int?
    var number: Int?
}
