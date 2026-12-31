import Foundation

/// A folder chosen in Files. Its media stays where it is.
struct FolderSource: Identifiable, Codable, Hashable, Sendable {
    let id: UUID
    var name: String
    /// Permission that survives a relaunch. It belongs to this device only.
    var bookmark: Data
    /// The recording that was opened last, also when it is one part of a CUE sheet.
    var last: Track?
    /// Removed from the list, but still known, so positions and bookmarks work when the folder comes back.
    var isHidden = false
}
