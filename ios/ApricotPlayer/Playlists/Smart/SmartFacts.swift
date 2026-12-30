import Foundation

/// What the rules need to know, taken once, so a list does not change under
/// VoiceOver while something plays.
struct SmartFacts: Sendable {
    var tracks: [Track] = []
    var counts: [String: Int] = [:]
    var favorites: Set<String> = []
    var later: Set<String> = []
    var downloaded: Set<String> = []
    var started: Set<String> = []
    var monthCounts: [String: Int] = [:]
    var daysSince: [String: Int] = [:]
    /// The place in the history; 0 played last.
    var recency: [String: Int] = [:]
    /// In beats per minute, only where known.
    var tempos: [String: Double] = [:]
    /// Seconds since the download.
    var downloadAges: [String: Double] = [:]
    /// Episodes of subscribed podcasts, `true` for played ones.
    var episodes: [String: Bool] = [:]
}
