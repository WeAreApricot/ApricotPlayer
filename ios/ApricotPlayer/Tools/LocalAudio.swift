import Foundation

@MainActor
enum LocalAudio {
    /// True when tools can work on the track. A file in a chosen folder may still need a download.
    static func isLocal(_ track: Track, library: Library, downloads: Downloads) -> Bool {
        FolderLocation(track.url) != nil || downloads.localURL(for: track) != nil || library.resolvedURL(for: track).isFileURL
    }

    /// Finds the file of a track and waits for its content.
    static func open(
        _ track: Track, library: Library, willDownload: @escaping @Sendable () async -> Void = {}
    ) async throws -> LocalFile {
        var file: LocalFile
        if let location = FolderLocation(track.url) {
            file = try await FolderStore.shared.open(location, willDownload: willDownload)
        } else {
            let url = library.resolvedURL(for: track)
            guard url.isFileURL, FileManager.default.isReadableFile(atPath: url.path(percentEncoded: false)) else {
                throw FolderError.missingFile(track.title)
            }
            file = LocalFile(url: url)
        }
        file.segment = track.segment
        return file
    }

    /// The whole file when it is in the app already. A part of a file and a file in a chosen folder need `open`.
    static func url(for track: Track, library: Library, downloads: Downloads) -> URL? {
        guard !track.needsPreparedFile else { return nil }
        if let url = downloads.localURL(for: track) { return url }
        let url = library.resolvedURL(for: track)
        return url.isFileURL && FileManager.default.isReadableFile(atPath: url.path(percentEncoded: false)) ? url : nil
    }

    /// Avoids resolving every file permission only to draw a list.
    static func tracks(library: Library, downloads: Downloads) -> [Track] {
        var seen: Set<String> = []
        return (library.tracks.filter { $0.kind == .file } + downloads.items.filter { downloads.localURL(for: $0) != nil })
            .filter { seen.insert($0.id).inserted }
    }
}
