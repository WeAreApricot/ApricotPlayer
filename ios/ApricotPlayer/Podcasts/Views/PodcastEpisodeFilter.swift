import Foundation

enum PodcastEpisodeFilter: CaseIterable, Identifiable {
    case all, unplayed, inProgress, downloaded

    var id: Self { self }

    var name: String {
        switch self {
        case .all: String(localized: "Vse epizode")
        case .unplayed: String(localized: "Neposlušane")
        case .inProgress: String(localized: "Začete")
        case .downloaded: String(localized: "Prenesene")
        }
    }

    /// `kept` holds rows that stay although they no longer match.
    func apply(to episodes: [PodcastEpisode], downloaded: Set<String>, started: Set<String> = [], query: String,
               kept: Set<String> = []) -> [PodcastEpisode] {
        guard self != .all || !query.isEmpty else { return episodes }
        return episodes.filter { episode in
            if kept.contains(episode.id) { return true }
            let isIncluded = switch self {
            case .all: true
            case .unplayed: !episode.isPlayed
            case .inProgress: !episode.isPlayed && started.contains(episode.id)
            case .downloaded: downloaded.contains(episode.id)
            }
            return isIncluded && (query.isEmpty || episode.title.localizedStandardContains(query)
                || episode.summary.localizedStandardContains(query))
        }
    }
}
