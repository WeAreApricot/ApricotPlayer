import Foundation

/// Where the picker takes tracks from.
enum PlaylistSource: String, CaseIterable, Identifiable {
    case all, files, favorites, later, history, downloads

    var id: Self { self }

    var name: String {
        switch self {
        case .all: "Vse"
        case .files: "Datoteke"
        case .favorites: "Priljubljene"
        case .later: "Poslušaj pozneje"
        case .history: "Zgodovina"
        case .downloads: "Prenosi"
        }
    }

    @MainActor
    func tracks(library: Library, downloads: Downloads) -> [Track] {
        switch self {
        case .all: SmartFacts(library: library, downloads: downloads).tracks
        case .files: library.tracks
        case .favorites: library.favorites
        case .later: library.later
        case .history: library.history
        case .downloads: downloads.items
        }
    }
}
