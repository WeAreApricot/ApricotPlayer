import Foundation

enum ServiceError: LocalizedError, Equatable {
    case offline
    /// There is no sign-in, or the service no longer accepts it.
    case signIn
    /// The user refused the sign-in on the service's page.
    case denied
    /// The user left out a permission on the service's page.
    case permissions
    case notAllowed
    case notFound
    /// The daily allowance of the app is used up.
    case quota
    case busy
    case keychain
    case unreadable
    case spotifyRefused
    case spotifyPremium
    case spotifyDevice
    /// Spotify gives other apps only the lists of the user.
    case spotifyHiddenList

    var errorDescription: String? {
        switch self {
        case .offline: String(localized: "Ni povezave ali strežnik ni dosegljiv. Preveri povezavo in poskusi znova.")
        case .signIn: String(localized: "Za to se prijavi.")
        case .denied: String(localized: "Prijava ni bila dovoljena.")
        case .permissions: String(localized: "Na strani za prijavo dovoli vse, kar je našteto, in se prijavi znova.")
        case .notAllowed: String(localized: "Storitev tega ne dovoli.")
        case .notFound: String(localized: "Te vsebine ni več ali pa ni javna.")
        case .quota: String(localized: "Dnevna omejitev za ApricotPlayer je porabljena. Poskusi jutri ali odpri vsebino v aplikaciji storitve.")
        case .busy: String(localized: "Preveč zahtev naenkrat. Poskusi znova čez trenutek.")
        case .keychain: String(localized: "Prijave ni bilo mogoče shraniti v Keychain.")
        case .unreadable: String(localized: "Odgovora storitve ni mogoče prebrati.")
        case .spotifyRefused: String(localized: "Spotify je zavrnil dostop. Med preizkušanjem ga dovoli samo računom, ki so dodani med preizkuševalce.")
        case .spotifyPremium: String(localized: "Za upravljanje predvajanja Spotify zahteva Premium.")
        case .spotifyDevice: String(localized: "Spotify ni odprt na nobeni napravi. Odpri ga, začni predvajati in se vrni sem.")
        case .spotifyHiddenList: String(localized: "Spotify vsebine tega seznama drugim aplikacijam ne pokaže. Seznam lahko vseeno predvajaš.")
        }
    }
}
