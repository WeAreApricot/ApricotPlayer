import Foundation

enum LyricsError: LocalizedError, Equatable {
    case empty, notFound, instrumental, unavailable

    var errorDescription: String? {
        switch self {
        case .empty: String(localized: "V datoteki ni besedila. Izberi datoteko LRC ali TXT.")
        case .notFound: String(localized: "Za ta naslov in izvajalca ni besedila. Preveri zapis ali poskusi brez dodatkov v naslovu.")
        case .instrumental: String(localized: "Skladba je zapisana kot instrumentalna in nima besedila.")
        case .unavailable: String(localized: "Besedila zdaj ni mogoče pridobiti. Preveri povezavo in poskusi znova.")
        }
    }
}
