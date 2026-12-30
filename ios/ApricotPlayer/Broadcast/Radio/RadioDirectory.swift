import Foundation

/// The catalog's lists of station properties.
enum RadioDirectory: String, Hashable, CaseIterable, Identifiable, Sendable {
    case countries, regions = "states", languages, tags, codecs

    var id: Self { self }

    var title: String {
        switch self {
        case .countries: String(localized: "Države")
        case .regions: String(localized: "Regije")
        case .languages: String(localized: "Jeziki")
        case .tags: String(localized: "Oznake")
        case .codecs: String(localized: "Kodeki")
        }
    }
}
