import Foundation

struct Lyrics: Codable, Equatable, Sendable {
    enum Source: String, Codable, Sendable {
        case imported, sidecar, embedded, online

        var name: LocalizedStringResource {
            switch self {
            case .imported: "Uvoženo besedilo"
            case .sidecar: "Besedilo iz datoteke ob posnetku"
            case .embedded: "Besedilo, shranjeno v posnetku"
            case .online: "Besedilo s spleta, LRCLIB"
            }
        }
    }

    var text: String
    var source: Source
}
