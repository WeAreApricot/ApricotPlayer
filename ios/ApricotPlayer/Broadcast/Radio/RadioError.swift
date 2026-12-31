import Foundation

enum RadioError: LocalizedError, Equatable {
    case connection
    case busy
    case http(Int)
    case invalidData
    case invalidStation
    case voteRejected(String)
    case incompleteStation
    case badAddress
    case unreadableStation
    case cannotSave
    case noSong

    var errorDescription: String? {
        switch self {
        case .connection: String(localized: "Povezava z imenikom radijskih postaj ni uspela. Preveri internetno povezavo.")
        case .busy: String(localized: "Imenik radijskih postaj je zaseden. Poskusi znova čez trenutek.")
        case .http(let code): String(localized: "Imenik radijskih postaj je vrnil napako (HTTP \(String(code))).")
        case .invalidData: String(localized: "Imenik radijskih postaj je poslal podatke, ki jih ni bilo mogoče prebrati.")
        case .invalidStation: String(localized: "Ta postaja ima v imeniku neveljavno oznako.")
        case .voteRejected(let reason):
            reason.isEmpty
                ? String(localized: "Imenik radijskih postaj glasu ni sprejel.")
                : String(localized: "Imenik radijskih postaj glasu ni sprejel: \(reason)")
        case .incompleteStation: String(localized: "Vnesi ime postaje in naslov toka.")
        case .badAddress: String(localized: "Naslov toka se mora začeti s http:// ali https://.")
        case .unreadableStation: String(localized: "Seznama predvajanja postaje ni bilo mogoče prebrati ali pa ne navaja nobenega toka.")
        case .cannotSave: String(localized: "Podatkov radia ni bilo mogoče shraniti na tem iPhonu.")
        case .noSong: String(localized: "Za to postajo ni podatkov o skladbi.")
        }
    }

    init(_ failure: HTTPFailure) {
        self = switch failure {
        case .connection, .insecure, .insecureRedirect: .connection
        case .status(429): .busy
        case .status(let code): .http(code)
        case .tooLarge: .invalidData
        }
    }
}
