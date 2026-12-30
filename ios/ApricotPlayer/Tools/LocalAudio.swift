import Foundation

@MainActor
enum LocalAudio {
    /// The file that tools may read, or nil when the track only exists online.
    static func url(for track: Track, library: Library, downloads: Downloads) -> URL? {
        if let downloaded = downloads.localURL(for: track) { return downloaded }
        let resolved = library.resolvedURL(for: track)
        return resolved.isFileURL ? resolved : nil
    }

    /// Avoids resolving every file permission only to draw a list.
    static func tracks(library: Library, downloads: Downloads) -> [Track] {
        var seen: Set<String> = []
        return (library.tracks.filter { $0.kind == .file } + downloads.items.filter { downloads.localURL(for: $0) != nil })
            .filter { seen.insert($0.id).inserted }
    }
}
