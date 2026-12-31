/// A list of the catalog.
enum RadioCategory: Hashable, Sendable {
    case all, mostPlayed, trending, mostVoted, recentClicks, updated
    case country(code: String, name: String)
    case region(country: String, name: String)
    case language(String)
    case tag(String)
    case codec(String)

    var order: String {
        switch self {
        case .mostPlayed: "clickcount"
        case .trending: "clicktrend"
        case .mostVoted: "votes"
        case .recentClicks: "clicktimestamp"
        case .updated: "lastchangetime"
        default: "name"
        }
    }

    var filters: RadioFilters {
        switch self {
        case .country(let code, _): RadioFilters(country: code)
        case .region(_, let name): RadioFilters(region: name)
        case .language(let name): RadioFilters(language: name)
        case .tag(let name): RadioFilters(tags: name)
        case .codec(let name): RadioFilters(codec: name)
        default: RadioFilters()
        }
    }
}
