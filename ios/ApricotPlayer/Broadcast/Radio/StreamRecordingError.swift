import Foundation

enum StreamRecordingError: LocalizedError, Equatable {
    case unsupported, connection, notEnoughSpace, cannotSave, empty

    var errorDescription: String? {
        switch self {
        case .unsupported: String(localized: "Toka te postaje ni mogoče posneti. Snemanje podpira toke MP3 in AAC.")
        case .connection: String(localized: "Povezava s postajo ni uspela, zato se snemanje ni začelo.")
        case .notEnoughSpace: String(localized: "Na iPhonu ni dovolj prostora za snemanje.")
        case .cannotSave: String(localized: "Posnetka ni bilo mogoče shraniti.")
        case .empty: String(localized: "Postaja ni poslala zvoka, zato ni posnetka.")
        }
    }
}
