import Foundation

/// Why the folder picker is open.
enum FolderPick: Equatable {
    case new
    /// Renews the permission of a known folder.
    case again(UUID)
}
