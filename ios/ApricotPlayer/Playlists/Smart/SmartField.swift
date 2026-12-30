import Foundation

/// What a rule looks at.
enum SmartField: String, CaseIterable, Codable, Identifiable, Sendable {
    case playCount, monthCount, daysSince, minutes, title, author, kind, favorite, later, downloaded, started

    var id: Self { self }

    var name: String {
        switch self {
        case .playCount: "Število predvajanj"
        case .monthCount: "Predvajanja ta mesec"
        case .daysSince: "Dni od zadnjega predvajanja"
        case .minutes: "Trajanje v minutah"
        case .title: "Naslov"
        case .author: "Avtor ali vir"
        case .kind: "Vrsta vsebine"
        case .favorite: "Priljubljeno"
        case .later: "Poslušaj pozneje"
        case .downloaded: "Preneseno"
        case .started: "Začeto in nedokončano"
        }
    }

    var comparisons: [SmartComparison] {
        switch self {
        case .playCount, .monthCount, .daysSince, .minutes: [.atLeast, .atMost]
        case .title, .author: [.contains, .excludes]
        case .kind, .favorite, .later, .downloaded, .started: [.yes, .no]
        }
    }
}
