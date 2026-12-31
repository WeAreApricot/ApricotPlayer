import Foundation

/// A downloaded title and its audio files, kept as `info.json` next to them.
struct VaultSavedTitle: Identifiable, Hashable, Codable, Sendable {
    struct Recording: Hashable, Codable, Sendable {
        /// The name inside the package, or an empty text for a single file.
        var member: String
        var name: String
        /// The folder inside the package, for example a season.
        var group: String
        var file: String
    }

    var title: VaultTitle
    var recordings: [Recording]
    /// Files in a format that iPhone cannot play.
    var skipped = 0
    /// Missing for downloads from before streaming. They keep the identity that their positions and bookmarks use.
    var sharesIdentity: Bool?

    var id: String { title.id }
}
