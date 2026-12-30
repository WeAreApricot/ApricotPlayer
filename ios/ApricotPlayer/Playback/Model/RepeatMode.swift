import Foundation

enum RepeatMode: String, CaseIterable, Identifiable, Codable, Sendable {
    case off, one, all

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .off: "Brez ponavljanja"
        case .one: "Ponavljaj trenutno"
        case .all: "Ponavljaj vrsto"
        }
    }
}
