import Foundation

enum PlaylistFileError: LocalizedError {
    case unknownFormat, tooLarge, unreadable, stream, empty

    var errorDescription: String? {
        switch self {
        case .unknownFormat: String(localized: "Ta vrsta seznama ni podprta. Uporabi M3U, M3U8, PLS, XSPF, ASX, CUE ali JSON.")
        case .tooLarge: String(localized: "Datoteka je prevelika za seznam predvajanja.")
        case .unreadable: String(localized: "Datoteka je poškodovana ali ni seznam predvajanja.")
        case .stream: String(localized: "Datoteka opisuje en sam pretok in ne seznama posnetkov. Odpri njegovo spletno povezavo.")
        case .empty: String(localized: "V datoteki ni nobenega vnosa.")
        }
    }
}
