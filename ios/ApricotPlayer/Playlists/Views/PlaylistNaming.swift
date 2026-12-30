import Foundation

/// What the name screen is open for.
enum PlaylistNaming: Identifiable, Hashable {
    case create
    case rename(Playlist)

    var id: String {
        switch self {
        case .create: "create"
        case .rename(let playlist): playlist.id.uuidString
        }
    }

    var title: String {
        switch self {
        case .create: String(localized: "Nov seznam")
        case .rename: String(localized: "Preimenuj seznam")
        }
    }

    var currentName: String {
        switch self {
        case .create: ""
        case .rename(let playlist): playlist.name
        }
    }
}
