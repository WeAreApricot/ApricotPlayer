import Foundation

enum ChannelKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case live, movie, series, episode

    var id: Self { self }

    var title: String {
        switch self {
        case .live: String(localized: "TV v živo")
        case .movie: String(localized: "Filmi")
        case .series: String(localized: "Serije")
        case .episode: String(localized: "Epizode")
        }
    }

    var symbol: String {
        switch self {
        case .live: "tv"
        case .movie: "film"
        case .series, .episode: "rectangle.stack"
        }
    }
}
