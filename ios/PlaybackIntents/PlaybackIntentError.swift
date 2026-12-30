import AppIntents

enum PlaybackIntentError: Error, CustomLocalizedStringResourceConvertible {
    case unavailable, nothingToPlay, cannotSkip, cannotBookmark, missing
    /// Text already prepared by the player.
    case failed(String)

    var localizedStringResource: LocalizedStringResource {
        switch self {
        case .unavailable: "ApricotPlayer zdaj ni na voljo. Odpri aplikacijo in poskusi znova."
        case .nothingToPlay: "Ni posnetka za nadaljevanje. Izberi ga v ApricotPlayerju."
        case .cannotSkip: "Te vsebine zdaj ni mogoče previjati. Najprej jo začni predvajati."
        case .cannotBookmark: "Pri tej vsebini zaznamki niso na voljo."
        case .missing: "Te izbire ni več v ApricotPlayerju."
        case .failed(let text): "\(text)"
        }
    }
}
