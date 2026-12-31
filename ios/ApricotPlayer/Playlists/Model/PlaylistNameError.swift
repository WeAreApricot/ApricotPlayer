import Foundation

enum PlaylistNameError: LocalizedError {
    case empty, taken

    var errorDescription: String? {
        switch self {
        case .empty: String(localized: "Vpiši ime seznama.")
        case .taken: String(localized: "Seznam s tem imenom že obstaja. Izberi drugo ime.")
        }
    }
}
