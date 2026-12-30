import Foundation

enum SmartComparison: String, Codable, Identifiable, Sendable {
    case atLeast, atMost, contains, excludes, yes, no

    var id: Self { self }

    func name(for field: SmartField) -> String {
        switch self {
        case .atLeast: "najmanj"
        case .atMost: "največ"
        case .contains: "vsebuje"
        case .excludes: "ne vsebuje"
        case .yes: field == .kind ? "je" : "da"
        case .no: field == .kind ? "ni" : "ne"
        }
    }
}
