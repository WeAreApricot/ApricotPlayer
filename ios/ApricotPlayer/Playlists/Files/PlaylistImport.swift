import Foundation

/// What a playlist file gave.
struct PlaylistImport: Equatable, Sendable {
    var title: String
    var tracks: [Track]
    /// The names of the entries that could not be added.
    var skipped: [String]

    /// Reads one chosen file. The library is passed in, so known tracks keep
    /// their identity, position and marks.
    @concurrent
    static func read(_ url: URL, known: [Track]) async throws -> PlaylistImport {
        let access = url.startAccessingSecurityScopedResource()
        defer { if access { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= PlaylistFileParser.maximumSize else { throw PlaylistFileError.tooLarge }
        let file = try PlaylistFileParser.parse(Data(contentsOf: url), fileExtension: url.pathExtension)
        let resolver = PlaylistEntryResolver(known: known, folder: url.deletingLastPathComponent())
        return make(file, name: url.deletingPathExtension().lastPathComponent, resolver: resolver)
    }

    static func make(_ file: PlaylistFile, name: String, resolver: PlaylistEntryResolver) -> PlaylistImport {
        var result = PlaylistImport(title: file.title.isEmpty ? name : file.title, tracks: [], skipped: [])
        for entry in file.entries {
            if let track = resolver.track(for: entry) {
                result.tracks.append(track)
            } else {
                result.skipped.append(entry.label)
            }
        }
        return result
    }

    /// What the user hears; names a few missing entries.
    var report: String {
        let added = PlaylistText.tracks(tracks.count)
        guard !skipped.isEmpty else { return String(localized: "Dodano: \(added).") }
        let left = PlaylistText.tracks(skipped.count)
        let names = skipped.prefix(3).joined(separator: ", ")
        if skipped.count > 3 {
            return String(localized: "Dodano: \(added). Izpuščeno: \(left): \(names) in še \(skipped.count - 3). Manjkajoče datoteke najprej uvozi v knjižnico, nato seznam uvozi znova.")
        }
        return String(localized: "Dodano: \(added). Izpuščeno: \(left): \(names). Manjkajoče datoteke najprej uvozi v knjižnico, nato seznam uvozi znova.")
    }
}
