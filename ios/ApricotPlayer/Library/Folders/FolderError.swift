import Foundation

enum FolderError: LocalizedError, Equatable {
    case unavailable(String)
    case forgotten
    case missingFile(String)
    case damagedList

    var errorDescription: String? {
        switch self {
        case .unavailable(let name):
            String(localized: "Mapa »\(name)« ni dosegljiva. Preveri povezavo s strežnikom ali oblakom in poskusi znova. Če je dovoljenje poteklo, mapo izberi znova.")
        case .forgotten:
            String(localized: "Te mape ni več na seznamu. V Datotekah odpri Mape brez kopiranja in jo dodaj znova.")
        case .missingFile(let name):
            String(localized: "Datoteke »\(name)« ni več v mapi. Morda je bila premaknjena ali preimenovana.")
        case .damagedList:
            String(localized: "Seznama map ni mogoče prebrati. Stara datoteka je ohranjena, mape pa dodaj znova.")
        }
    }
}
