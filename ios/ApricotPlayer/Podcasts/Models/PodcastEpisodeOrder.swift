import Foundation

enum PodcastEpisodeOrder: String, Codable, CaseIterable, Identifiable, Sendable {
    case newest, oldest, title, shortest

    var id: Self { self }

    var name: LocalizedStringResource {
        switch self {
        case .newest: "Najnovejše najprej"
        case .oldest: "Najstarejše najprej"
        case .title: "Po naslovu"
        case .shortest: "Najkrajše najprej"
        }
    }

    /// Expects the stored order, which is newest first.
    func apply(to episodes: [PodcastEpisode]) -> [PodcastEpisode] {
        switch self {
        case .newest: episodes
        case .oldest: episodes.reversed()
        case .title: episodes.sorted { $0.title.localizedStandardCompare($1.title) == .orderedAscending }
        case .shortest: episodes.sorted { ($0.duration ?? .infinity) < ($1.duration ?? .infinity) }
        }
    }
}
