import Foundation

enum DriveError: LocalizedError, Equatable {
    case signIn
    case denied
    case forbidden
    case quota
    case offline
    case concurrent
    case damaged
    case newerFormat
    case locked
    case encryptionOff
    case untrusted
    case replaced
    case changed
    case local

    /// Automatic sync waits for the user, because trying again cannot help.
    var needsUser: Bool {
        switch self {
        case .offline, .concurrent, .changed, .quota: false
        default: true
        }
    }

    var errorDescription: String? {
        switch self {
        case .signIn:
            String(localized: "Google Drive potrebuje novo prijavo.")
        case .denied:
            String(localized: "Prijava v Google ni bila dovoljena.")
        case .forbidden:
            String(localized: "Google Drive je zavrnil dostop. Prijavi se znova in dovoli dostop do podatkov ApricotPlayerja.")
        case .quota:
            String(localized: "V Google Drive ni več prostora. Sprosti prostor in poskusi znova.")
        case .offline:
            String(localized: "Google Drive ni dosegljiv. Spremembe počakajo na iPhonu do naslednje sinhronizacije.")
        case .concurrent:
            String(localized: "Druga naprava ravno sinhronizira. Poskusi znova čez trenutek.")
        case .damaged:
            String(localized: "Podatkov v Google Drive ni mogoče prebrati. Morda jih je ustvarila novejša različica. Nič ni spremenjeno.")
        case .newerFormat:
            String(localized: "Podatke v Google Drive je ustvarila novejša različica. Posodobi ApricotPlayer na iPhonu. Nič ni spremenjeno.")
        case .locked:
            String(localized: "To geslo ali obnovitveni ključ ne odpre podatkov v Google Drive.")
        case .encryptionOff:
            String(localized: "Na drugi napravi je šifriranje izklopljeno. Za nadaljevanje prekini povezavo na iPhonu in ga poveži znova.")
        case .untrusted:
            String(localized: "Ta iPhone je bil odstranjen iz sinhronizacije. Prekini povezavo in se poveži znova z obnovitvenim ključem.")
        case .replaced:
            String(localized: "Podatki v Google Drive so bili izbrisani ali začeti znova. Prekini povezavo na iPhonu in ga poveži znova.")
        case .changed:
            String(localized: "Podatki so se medtem spremenili. Poskusi znova.")
        case .local:
            String(localized: "Podatkov za sinhronizacijo na iPhonu ni mogoče prebrati ali shraniti. Če se to ponovi, prekini povezavo in poveži iPhone znova.")
        }
    }

    /// The keys of `error.rs` in VaultBridge.
    init(bridge key: String) {
        self = switch key {
        case "drive_locked": .locked
        case "drive_invalid": .damaged
        case "drive_untrusted": .untrusted
        case "drive_replaced": .replaced
        case "drive_changed": .changed
        default: .local
        }
    }
}
