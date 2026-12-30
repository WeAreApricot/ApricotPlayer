import Foundation

/// Apple Podcasts directory genres; raw values are Apple's identifiers.
enum PodcastGenre: Int, CaseIterable, Identifiable, Hashable, Sendable {
    case arts = 1301, business = 1321, comedy = 1303, education = 1304, fiction = 1483
    case health = 1512, history = 1487, family = 1305, leisure = 1502, music = 1310
    case news = 1489, science = 1533, society = 1324, sports = 1545, technology = 1318
    case trueCrime = 1488, film = 1309, religion = 1314, government = 1511

    var id: Int { rawValue }

    var name: String {
        switch self {
        case .arts: String(localized: "Umetnost")
        case .business: String(localized: "Posel")
        case .comedy: String(localized: "Humor")
        case .education: String(localized: "Izobraževanje")
        case .fiction: String(localized: "Leposlovje")
        case .health: String(localized: "Zdravje in rekreacija")
        case .history: String(localized: "Zgodovina")
        case .family: String(localized: "Otroci in družina")
        case .leisure: String(localized: "Prosti čas")
        case .music: String(localized: "Glasba")
        case .news: String(localized: "Novice")
        case .science: String(localized: "Znanost")
        case .society: String(localized: "Družba in kultura")
        case .sports: String(localized: "Šport")
        case .technology: String(localized: "Tehnologija")
        case .trueCrime: String(localized: "Resnični zločini")
        case .film: String(localized: "Film in televizija")
        case .religion: String(localized: "Religija in duhovnost")
        case .government: String(localized: "Država in uprava")
        }
    }
}
