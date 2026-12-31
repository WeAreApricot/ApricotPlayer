import Foundation

enum SyncCategory: String, Codable, CaseIterable, Sendable {
    // Raw values are the desktop names in Drive archives.
    case favorites
    case later = "listen_later"
    case playlists
    case bookmarks
    case positions
    case history

    /// The file in the desktop data folder.
    var fileName: String {
        switch self {
        case .favorites: "favorites.json"
        case .later: "listen-later.json"
        case .playlists: "playlists.json"
        case .bookmarks: "bookmarks.json"
        case .positions: "playback_positions.json"
        case .history: "history.json"
        }
    }

    var title: String {
        switch self {
        case .favorites: String(localized: "Priljubljene")
        case .later: String(localized: "Poslušaj pozneje")
        case .playlists: String(localized: "Seznami")
        case .bookmarks: String(localized: "Zaznamki")
        case .positions: String(localized: "Položaji")
        case .history: String(localized: "Zgodovina")
        }
    }

    /// Accepts the copies Files makes, such as "favorites (1).json".
    init?(importedFileName name: String) {
        let name = name.lowercased()
        guard name.hasSuffix(".json") else { return nil }
        let match = Self.allCases.first { category in
            let stem = category.fileName.dropLast(5)
            guard name.hasPrefix(stem) else { return false }
            let rest = name.dropFirst(stem.count).dropLast(5)
            return rest.allSatisfy { $0.isWhitespace || $0.isNumber || "()".contains($0) }
        }
        guard let match else { return nil }
        self = match
    }
}
