import Foundation

enum SyncError: LocalizedError, Equatable {
    case unreadable(String)
    case damaged(String)
    case tooLarge(String)
    case unknownFile(String)
    case encryptedArchive
    case wrongSecret
    case newerFormat
    case changed
    case folderUnavailable
    case writeFailed
    case localStorage
    case nothingToUndo

    var errorDescription: String? {
        switch self {
        case .unreadable(let name):
            String(localized: "Datoteke \(name) ni mogoče prebrati. Preveri povezavo in dostop do mape.")
        case .damaged(let name):
            String(localized: "Datoteka \(name) ni veljavna. Nič ni spremenjeno.")
        case .tooLarge(let name):
            String(localized: "Datoteka \(name) je prevelika. Nič ni spremenjeno.")
        case .unknownFile(let name):
            String(localized: "Datoteke \(name) ne poznam. Izberi datoteko iz mape s podatki ApricotPlayerja ali varnostno kopijo .apricot.")
        case .encryptedArchive:
            String(localized: "Ta varnostna kopija je šifrirana. Vnesi geslo ali obnovitveni ključ.")
        case .wrongSecret:
            String(localized: "To geslo ali obnovitveni ključ ne odpre varnostne kopije.")
        case .newerFormat:
            String(localized: "Podatke je ustvarila novejša različica. Nič ni spremenjeno.")
        case .changed:
            String(localized: "Podatki na računalniku so se med pregledom spremenili. Znova preglej spremembe.")
        case .folderUnavailable:
            String(localized: "Mapa ni več dosegljiva. Izberi jo znova.")
        case .writeFailed:
            String(localized: "V mapo ni bilo mogoče zapisati vseh datotek. Podatki na iPhonu niso spremenjeni. Preveri dostop in poskusi znova.")
        case .localStorage:
            String(localized: "Varnostne kopije na iPhonu ni bilo mogoče shraniti ali prebrati.")
        case .nothingToUndo:
            String(localized: "Ni sinhronizacije, ki bi jo bilo mogoče razveljaviti.")
        }
    }
}
