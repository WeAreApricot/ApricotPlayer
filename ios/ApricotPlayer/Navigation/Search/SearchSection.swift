import Foundation

/// The kinds of results, always in this order.
enum SearchSection: CaseIterable, Hashable {
    case tracks, playlists, bookmarks, feeds, episodes, stations, channels
    case onlinePodcasts, onlineStations, onlineVault

    static let online: [SearchSection] = allCases.filter(\.isOnline)

    var isOnline: Bool {
        switch self {
        case .onlinePodcasts, .onlineStations, .onlineVault: true
        default: false
        }
    }

    var title: LocalizedStringResource {
        switch self {
        case .tracks: "Posnetki"
        case .playlists: "Seznami predvajanja"
        case .bookmarks: "Zaznamki"
        case .feeds: "Naročnine"
        case .episodes: "Epizode"
        case .stations: "Moje postaje"
        case .channels: "Kanali IPTV"
        case .onlinePodcasts: "Podkasti na spletu"
        case .onlineStations: "Radio na spletu"
        case .onlineVault: "AudioVault na spletu"
        }
    }

    var wholeTitle: LocalizedStringResource {
        switch self {
        case .tracks: "Pokaži vse najdene posnetke"
        case .playlists: "Pokaži vse najdene sezname"
        case .bookmarks: "Pokaži vse najdene zaznamke"
        case .feeds: "Pokaži vse najdene naročnine"
        case .episodes: "Pokaži vse najdene epizode"
        case .stations: "Pokaži vse najdene moje postaje"
        case .channels: "Pokaži vse najdene kanale"
        case .onlinePodcasts: "Pokaži vse podkaste s spleta"
        case .onlineStations: "Pokaži vse postaje s spleta"
        case .onlineVault: "Pokaži vse naslove AudioVault"
        }
    }

    var wholeID: String { "all:\(self)" }
}
