import Foundation

enum PlaylistNameError: LocalizedError {
    case empty, taken

    var errorDescription: String? {
        switch self {
        case .empty: "Vpiši ime seznama."
        case .taken: "Seznam s tem imenom že obstaja. Izberi drugo ime."
        }
    }
}
