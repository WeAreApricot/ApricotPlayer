import Foundation

enum TranscriptionError: LocalizedError, Equatable {
    case unavailable
    case unsupportedLanguage(String)
    case modelMissing
    case noSpeech
    case interrupted

    var errorDescription: String? {
        switch self {
        case .unavailable: String(localized: "Ta naprava ne podpira prepisovanja govora.")
        case .unsupportedLanguage(let name): String(localized: "Jezika \(name) iOS na tej napravi ne podpira.")
        case .modelMissing: String(localized: "Jezikovni model ni prenesen. Preveri povezavo in prostor ter poskusi znova.")
        case .noSpeech: String(localized: "V posnetku ni bilo prepoznanega govora. Preveri, ali je izbran pravi jezik.")
        case .interrupted: String(localized: "iOS je ustavil prepisovanje v ozadju. Narejeni del je shranjen. Odpri prepis in nadaljuj.")
        }
    }
}
