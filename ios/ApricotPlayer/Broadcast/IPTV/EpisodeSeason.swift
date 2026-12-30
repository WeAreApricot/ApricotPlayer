import Foundation

struct EpisodeSeason: Identifiable {
    struct Episode: Identifiable {
        let track: Track
        var id: String { track.id }
    }

    let id: String
    var episodes: [Episode]

    /// Seasons in the order of the provider. The series is the subtitle, so an
    /// episode saved in the library says where it belongs.
    static func seasons(_ channels: [IPTVChannel], of series: IPTVChannel, in source: IPTVSource) -> [EpisodeSeason] {
        var result: [EpisodeSeason] = []
        for channel in channels {
            var track = channel.track(in: source)
            if !channel.number.isEmpty { track.title = String(localized: "\(channel.number). \(track.title)") }
            track.subtitle = IPTVChannel.shown(series.name)
            let episode = Episode(track: track)
            if result.last?.id == channel.group {
                result[result.count - 1].episodes.append(episode)
            } else {
                result.append(EpisodeSeason(id: channel.group, episodes: [episode]))
            }
        }
        return result
    }
}
