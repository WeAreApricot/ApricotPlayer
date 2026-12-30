import Foundation

/// A place inside a chosen folder. It names the folder by a lasting id, never by its address,
/// so choosing the folder again keeps the identity of every recording.
struct FolderLocation: Hashable, Sendable {
    private static let scheme = "apricot-folder"

    let source: UUID
    /// Relative to the chosen folder. Empty for the folder itself.
    let path: String

    init(source: UUID, path: String = "") {
        self.source = source
        self.path = path
    }

    init?(_ url: URL) {
        guard url.scheme == Self.scheme, let source = url.host().flatMap(UUID.init) else { return nil }
        self.init(source: source, path: String(url.path(percentEncoded: false).drop { $0 == "/" }))
    }

    var url: URL {
        var parts = URLComponents()
        parts.scheme = Self.scheme
        parts.host = source.uuidString.lowercased()
        parts.path = "/" + path
        // Every part is made here, so the address is always valid.
        return parts.url ?? URL(filePath: "/")
    }

    /// Servers and disks may spell the same letters differently, so the id uses one spelling.
    var trackID: String {
        "folder:\(source.uuidString.lowercased())/\(path.precomposedStringWithCanonicalMapping)"
    }

    var name: String { (path as NSString).lastPathComponent }
    var parent: FolderLocation { FolderLocation(source: source, path: (path as NSString).deletingLastPathComponent) }

    func child(_ name: String) -> FolderLocation {
        FolderLocation(source: source, path: path.isEmpty ? name : "\(path)/\(name)")
    }

    func resolved(in root: URL) -> URL {
        path.split(separator: "/").reduce(root) { $0.appending(path: String($1)) }
    }

    var track: Track {
        Track(title: (name as NSString).deletingPathExtension, url: url, subtitle: parent.name, kind: .file, id: trackID)
    }
}
