import Foundation

enum SmartComparison: String, Codable, Identifiable, Sendable {
    case between, atLeast, atMost, contains, excludes, yes, no

    var id: Self { self }

    func name(for field: SmartField) -> String {
        switch self {
        case .between: String(localized: "med")
        case .atLeast: String(localized: "najmanj")
        case .atMost: String(localized: "največ")
        case .contains: String(localized: "vsebuje")
        case .excludes: String(localized: "ne vsebuje")
        case .yes: field == .kind ? String(localized: "je") : String(localized: "da")
        case .no: field == .kind ? String(localized: "ni") : String(localized: "ne")
        }
    }
}
