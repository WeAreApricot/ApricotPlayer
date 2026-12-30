import Foundation

/// Which imported files a list shows.
enum FileScope: Hashable {
    /// The first screen: files that are not in a folder.
    case main
    case all
    case folder(String)
    case album(FileAlbum.ID)
    case artist(String)
    case audiobooks

    func tracks(in library: [Track]) -> [Track] {
        switch self {
        case .main: library.filter { $0.folder == nil }
        case .all: library
        case .folder(let name): library.filter { $0.folder == name }
        case .album(let id): FileAlbum.sorted(library.filter { FileAlbum.ID($0) == id })
        case .artist(let name): library.filter { $0.tags?.artist == name }
        case .audiobooks: library.filter(\.isAudiobook)
        }
    }

    var title: String {
        switch self {
        case .main: String(localized: "Datoteke")
        case .all: String(localized: "Vsi posnetki")
        case .folder(let name): name
        case .album(let id): id.name
        case .artist(let name): name
        case .audiobooks: String(localized: "Zvočne knjige")
        }
    }

    /// Names the remembered order of the list.
    var sortingKey: String {
        switch self {
        case .main: "files"
        case .all: "files.all"
        case .folder(let name): "files.folder.\(name)"
        case .album: "files.album"
        case .artist(let name): "files.artist.\(name)"
        case .audiobooks: "files.audiobooks"
        }
    }

    /// An album plays in its own order. Other lists follow the chosen one.
    var hasFixedOrder: Bool {
        if case .album = self { true } else { false }
    }
}
