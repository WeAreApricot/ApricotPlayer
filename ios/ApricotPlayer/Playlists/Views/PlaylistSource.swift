import Foundation

/// Where the picker takes tracks from.
enum PlaylistSource: String, CaseIterable, Identifiable {
    case all, files, favorites, later, history, downloads

    var id: Self { self }

    var name: String {
        switch self {
        case .all: String(localized: "Vse")
        case .files: String(localized: "Datoteke")
        case .favorites: String(localized: "Priljubljene")
        case .later: String(localized: "Poslušaj pozneje")
        case .history: String(localized: "Zgodovina")
        case .downloads: String(localized: "Prenosi")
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
