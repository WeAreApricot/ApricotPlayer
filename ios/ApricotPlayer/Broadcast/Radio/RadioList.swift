import Foundation

/// What a station screen shows.
enum RadioList: Hashable, Sendable {
    case category(RadioCategory)
    case search(String)
    case favorites
    case recent

    var title: String {
        switch self {
        case .category(.all): String(localized: "Vse postaje")
        case .category(.mostPlayed): String(localized: "Najbolj poslušane")
        case .category(.trending): String(localized: "Trenutno priljubljene")
        case .category(.mostVoted): String(localized: "Z največ glasovi")
        case .category(.recentClicks): String(localized: "Nedavno poslušane pri drugih")
        case .category(.updated): String(localized: "Nedavno posodobljene")
        case .category(.country(_, let name)), .category(.region(_, let name)), .category(.language(let name)),
            .category(.tag(let name)), .category(.codec(let name)): name
        case .search(let text): String(localized: "Zadetki za \(text)")
        case .favorites: String(localized: "Priljubljene postaje")
        case .recent: String(localized: "Nedavno predvajano")
        }
    }

    /// Filters are remembered for each list; all searches share theirs.
    var filterKey: String {
        switch self {
        case .category(let category):
            switch category {
            case .country(let code, _): "country:\(code)"
            case .region(let country, let name): "region:\(country):\(name)"
            case .language(let name): "language:\(name)"
            case .tag(let name): "tag:\(name)"
            case .codec(let name): "codec:\(name)"
            default: category.order == "name" ? "all" : category.order
            }
        case .search: "search"
        case .favorites: "favorites"
        case .recent: "recent"
        }
    }
}
