import Foundation

/// A subfolder, a recording or a CUE sheet inside a chosen folder.
struct FolderEntry: Identifiable, Hashable, Sendable {
    enum Kind: Hashable, Sendable { case folder, media, sheet }

    let location: FolderLocation
    let kind: Kind
    /// The content is still on a server.
    var isRemote = false

    var id: String { location.trackID }
}
