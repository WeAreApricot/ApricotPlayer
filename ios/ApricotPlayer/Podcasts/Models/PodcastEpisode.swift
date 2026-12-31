import Foundation

struct PodcastEpisode: Identifiable, Hashable, Codable, Sendable {
    /// Assigned when first seen and kept when the publisher moves the audio file.
    var id: String
    var guid = ""
    var title: String
    var summary = ""
    var mediaURL: URL?
    var pageURL: URL?
    var published: Date?
    var duration: Double?
    var artwork: URL?
    var isPlayed = false
    var playedAt: Date?
    var playCount = 0
    var isNew = false
    /// Position at which the user chose "unplayed", so the same position does not mark it again.
    var dismissedPosition: Double?
    /// Desktop fields that iPhone does not use, such as chapters.
    var extra: [String: PodcastJSONValue] = [:]

    func track(feedTitle: String, feedArtwork: URL? = nil) -> Track? {
        mediaURL.map {
            Track(title: title, url: $0, subtitle: feedTitle, kind: .episode, id: id,
                  duration: duration, artwork: artwork ?? feedArtwork)
        }
    }

    /// Feed keys have no fragment, so the first "#" ends the key.
    static func feedID(of episodeID: String) -> String? {
        guard episodeID.hasPrefix("podcast:"), let end = episodeID.firstIndex(of: "#") else { return nil }
        return String(episodeID[episodeID.index(episodeID.startIndex, offsetBy: 8)..<end])
    }

    static func makeID(feedID: String, guid: String, url: URL?, title: String) -> String {
        "podcast:\(feedID)#\(guid.isEmpty ? url?.absoluteString ?? title : guid)"
    }
}
