/// Playback choices of one podcast. `nil` speed means the speed of the player.
struct PodcastPlaybackRule: Equatable, Sendable {
    static let speeds = [0.5, 0.75, 0.9, 1, 1.1, 1.2, 1.25, 1.3, 1.4, 1.5, 1.6, 1.75, 2, 2.25, 2.5, 3]
    static let trimChoices = [0, 5, 10, 15, 20, 30, 45, 60, 90, 120, 180, 300]

    var speed: Double?
    var intro = 0
    var outro = 0
}
