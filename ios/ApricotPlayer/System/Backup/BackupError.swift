import Foundation

enum BackupError: LocalizedError {
    case notABackup, newer, tooLarge, unreadableData, restoreUndone, restoreBroken

    var errorDescription: String? {
        switch self {
        case .notABackup: String(localized: "Ta datoteka ni varnostna kopija ApricotPlayerja za iPhone ali je poškodovana. Nič se ni spremenilo.")
        case .newer: String(localized: "Kopijo je naredila novejša različica. Najprej posodobi ApricotPlayer. Nič se ni spremenilo.")
        case .tooLarge: String(localized: "Datoteka je prevelika za varnostno kopijo. Nič se ni spremenilo.")
        case .unreadableData: String(localized: "Dela tvojih podatkov trenutno ni mogoče prebrati, zato popolna kopija ni mogoča.")
        case .restoreUndone: String(localized: "Obnovitev ni uspela. Vrnjeno je prejšnje stanje. Preveri prostor na telefonu.")
        case .restoreBroken: String(localized: "Obnovitev ni uspela in prejšnjega stanja še ni bilo mogoče vrniti. Je shranjeno, zato bo ApricotPlayer ob naslednjem odpiranju poskusil znova.")
        }
    }
}
