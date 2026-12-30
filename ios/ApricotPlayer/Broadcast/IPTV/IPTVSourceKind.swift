import Foundation

enum IPTVSourceKind: String, Codable, CaseIterable, Identifiable, Sendable {
    case playlist, xtream, stalker

    var id: Self { self }

    var title: String {
        switch self {
        case .playlist: String(localized: "Seznam M3U")
        case .xtream: String(localized: "Prijava Xtream")
        case .stalker: String(localized: "Portal Stalker")
        }
    }
}
