import Foundation
import UniformTypeIdentifiers

/// One thing another app offered and ApricotPlayer accepts.
enum ShareSource {
    case link(URL, title: String)
    case file(NSItemProvider, type: UTType, title: String)

    var title: String {
        switch self {
        case .link(_, let title), .file(_, _, let title): title
        }
    }
}
