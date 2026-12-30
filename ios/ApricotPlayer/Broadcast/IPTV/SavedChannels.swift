import Foundation

/// Lists of channels from all sources.
enum SavedChannels: String, Hashable, CaseIterable {
    case favorites, recent

    var title: String {
        switch self {
        case .favorites: String(localized: "Priljubljeni kanali")
        case .recent: String(localized: "Nedavno predvajani kanali")
        }
    }

    var symbol: String {
        switch self {
        case .favorites: "heart"
        case .recent: "clock.arrow.circlepath"
        }
    }
}
