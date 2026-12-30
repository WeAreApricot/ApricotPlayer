import Foundation

enum PodcastEpisodeFilter: CaseIterable, Identifiable {
    case all, unplayed, downloaded

    var id: Self { self }

    var name: String {
        switch self {
        case .all: String(localized: "Vse epizode")
        case .unplayed: String(localized: "Neposlušane")
        case .downloaded: String(localized: "Prenesene")
        }
    }

    func apply(to episodes: [PodcastEpisode], downloaded: Set<String>, query: String) -> [PodcastEpisode] {
        episodes.filter { episode in
            let isIncluded = switch self {
            case .all: true
            case .unplayed: !episode.isPlayed
            case .downloaded: downloaded.contains(episode.id)
            }
            return isIncluded && (query.isEmpty || episode.title.localizedStandardContains(query)
                || episode.summary.localizedStandardContains(query))
        }
    }
}
