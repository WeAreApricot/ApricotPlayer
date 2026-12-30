import Foundation

extension PodcastEpisode {
    mutating func setPlayed(_ played: Bool, position: Double?) {
        isPlayed = played
        isNew = false
        playedAt = played ? .now : nil
        playCount = played ? max(1, playCount) : playCount
        dismissedPosition = played ? nil : position
    }

    func isFinished(at position: Double?) -> Bool {
        guard let position, let duration, duration > 0, position != dismissedPosition else { return false }
        return position >= max(duration * 0.95, duration - 60)
    }
}
