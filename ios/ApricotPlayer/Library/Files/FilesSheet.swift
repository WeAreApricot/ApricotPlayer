import Foundation

/// Sheets of a file list. Each one remembers which tracks it is about.
enum FilesSheet: Identifiable {
    case move(Set<Track.ID>)
    case convert([Track])
    case renameFolder(String)

    var id: String {
        switch self {
        case .move: "move"
        case .convert: "convert"
        case .renameFolder(let name): "rename:\(name)"
        }
    }
}
