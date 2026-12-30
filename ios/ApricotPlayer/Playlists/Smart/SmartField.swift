import Foundation

/// What a rule looks at.
enum SmartField: String, CaseIterable, Codable, Identifiable, Sendable {
    case playCount, monthCount, daysSince, minutes, tempo, title, author, kind, favorite, later, downloaded, downloadDays, started, episodePlayed

    var id: Self { self }

    var name: String {
        switch self {
        case .playCount: String(localized: "Število predvajanj")
        case .monthCount: String(localized: "Predvajanja ta mesec")
        case .daysSince: String(localized: "Dni od zadnjega predvajanja")
        case .minutes: String(localized: "Trajanje v minutah")
        case .tempo: String(localized: "Tempo (BPM)")
        case .title: String(localized: "Naslov")
        case .author: String(localized: "Avtor ali vir")
        case .kind: String(localized: "Vrsta vsebine")
        case .favorite: String(localized: "Priljubljeno")
        case .later: String(localized: "Poslušaj pozneje")
        case .downloaded: String(localized: "Preneseno")
        case .downloadDays: String(localized: "Dni od prenosa")
        case .started: String(localized: "Začeto in nedokončano")
        case .episodePlayed: String(localized: "Epizoda je poslušana")
        }
    }

    var comparisons: [SmartComparison] {
        switch self {
        case .tempo: [.between, .atLeast, .atMost]
        case .playCount, .monthCount, .daysSince, .minutes, .downloadDays: [.atLeast, .atMost]
        case .title, .author: [.contains, .excludes]
        case .kind, .favorite, .later, .downloaded, .started, .episodePlayed: [.yes, .no]
        }
    }
}
