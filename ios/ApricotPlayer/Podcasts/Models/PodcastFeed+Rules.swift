import Foundation

extension PodcastFeed {
    private static let speedKey = "speed_preset"
    private static let trimKey = "episode_trim_v1"

    /// Kept under the names of the desktop archive, so both apps read the same choice.
    var playbackRule: PodcastPlaybackRule {
        get {
            var rule = PodcastPlaybackRule()
            if let speed = extra[Self.speedKey]?.number, (0.25...4).contains(speed) { rule.speed = speed }
            if case .object(let trim) = extra[Self.trimKey] {
                rule.intro = Self.seconds(trim["intro"])
                rule.outro = Self.seconds(trim["outro"])
            }
            return rule
        }
        set {
            extra[Self.speedKey] = newValue.speed.map(PodcastJSONValue.double)
            let hasTrim = newValue.intro > 0 || newValue.outro > 0
            extra[Self.trimKey] = hasTrim
                ? .object(["intro": .double(Double(newValue.intro)), "outro": .double(Double(newValue.outro))]) : nil
        }
    }

    var downloads: PodcastDownloadRule {
        get { downloadRule ?? PodcastDownloadRule() }
        set { downloadRule = newValue }
    }

    var order: PodcastEpisodeOrder {
        get { episodeOrder ?? .newest }
        set { episodeOrder = newValue }
    }

    private static func seconds(_ value: PodcastJSONValue?) -> Int {
        guard let number = value?.number, (0...3600).contains(number) else { return 0 }
        return Int(number.rounded())
    }
}
