import Foundation

/// A playlist written for another device or program.
struct PlaylistExport: Sendable {
    let data: Data
    let format: PlaylistFormat
    let filename: String
    /// How many private channels and stations were left out.
    let skippedCount: Int

    init(_ playlist: Playlist, as format: PlaylistFormat) throws {
        var playlist = playlist
        if !SyncAddress.isShareable(name: playlist.name) { playlist.name = "ApricotPlayer" }
        self.format = format
        filename = Self.safeName(playlist.name) + "." + format.fileExtension
        switch format {
        case .json:
            let items = playlist.tracks.compactMap(DesktopPlaylistItem.init)
            let encoder = JSONEncoder()
            encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
            data = try encoder.encode(DesktopPlaylist(version: 1, title: playlist.name, items: items))
            skippedCount = playlist.tracks.count - items.count
        case .m3u, .m3u8:
            var text = "#EXTM3U\n#PLAYLIST:\(Self.oneLine(playlist.name))\n"
            var skipped = 0
            for track in playlist.tracks {
                guard let location = PlaylistLocation.shared(track), !location.contains(where: \.isNewline) else {
                    skipped += 1
                    continue
                }
                let seconds = track.duration.flatMap { $0.isFinite && $0 >= 0 && $0 < 1e9 ? Int($0.rounded()) : nil } ?? -1
                // A file name that starts like a comment would be skipped on import.
                text += "#EXTINF:\(seconds),\(Self.oneLine(track.title))\n\(location.hasPrefix("#") ? "./" : "")\(location)\n"
            }
            data = Data(text.utf8)
            skippedCount = skipped
        }
    }

    private static func oneLine(_ text: String) -> String {
        text.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    static func safeName(_ name: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:*?\"<>|").union(.controlCharacters).union(.newlines)
        let clean = name.components(separatedBy: forbidden).joined(separator: " ")
            .trimmingCharacters(in: .whitespaces.union(CharacterSet(charactersIn: ".")))
        return clean.isEmpty ? String(localized: "Seznam") : String(clean.prefix(80))
    }
}
