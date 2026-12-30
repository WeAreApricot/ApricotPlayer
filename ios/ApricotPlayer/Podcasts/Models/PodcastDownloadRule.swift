/// What happens to the automatic downloads of one podcast.
struct PodcastDownloadRule: Codable, Hashable, Sendable {
    static let keepChoices = [0, 1, 2, 3, 5, 10, 20]

    /// How many of the newest automatic downloads stay on the device; 0 keeps all.
    var keepsLast = 5
    var deletesAfterListening = false
    var wifiOnly = true
}
