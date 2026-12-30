import Foundation

/// Finds the file beside which lyrics can be. It never downloads the recording.
@MainActor
enum LyricsFile {
    static func locate(_ track: Track, library: Library) async -> LocalFile? {
        if let location = FolderLocation(track.url) {
            guard let root = try? await FolderStore.shared.root(of: location.source) else { return nil }
            return LocalFile(url: location.resolved(in: root), scope: root, segment: track.segment)
        }
        let url = library.resolvedURL(for: track)
        return url.isFileURL ? LocalFile(url: url, segment: track.segment) : nil
    }
}
