import Foundation

enum PodcastStorageError: LocalizedError, Equatable {
    case newerVersion, unreadable
    case damaged(String)

    var errorDescription: String? {
        switch self {
        case .newerVersion: String(localized: "Naročnine je shranila novejša različica aplikacije. Posodobi ApricotPlayer; podatki so ostali nedotaknjeni.")
        case .unreadable: String(localized: "Shranjenih naročnin trenutno ni mogoče prebrati. Podatki so ostali nedotaknjeni.")
        case .damaged(let name): String(localized: "Datoteka z naročninami je bila poškodovana. Izvirnik je shranjen kot \(name).")
        }
    }
}
