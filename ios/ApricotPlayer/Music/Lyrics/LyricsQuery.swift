import Foundation

/// What is sent when the listener asks for lyrics, and nothing else.
struct LyricsQuery: Equatable, Sendable {
    var title: String
    var artist = ""
    var album = ""
    var duration: Double?

    init(title: String, artist: String = "", album: String = "", duration: Double? = nil) {
        self.title = title
        self.artist = artist
        self.album = album
        self.duration = duration
    }

    /// The file's own tags are better than a file name such as "Artist - Song (Official Video)".
    @concurrent
    static func suggested(for track: Track, file: LocalFile?) async -> LyricsQuery {
        var found = MediaMetadata()
        if let file, file.segment == nil, let values = try? file.url.resourceValues(forKeys: CloudFile.keys), !CloudFile.isRemote(values) {
            found = await file.withAccess { await MediaMetadata.read(file.url) }
        }
        // The subtitle can be a server or the name of a private folder, which must not be sent.
        let author = track.kind == .direct || FolderLocation(track.url) != nil ? "" : track.subtitle
        // What the listener corrected in the library counts before the file.
        return LyricsQuery(rawTitle: track.tags == nil ? found.title ?? track.title : track.title,
                           artist: track.tags?.artist ?? found.tags.artist ?? "", author: author,
                           album: track.tags?.album ?? found.tags.album ?? "", duration: track.duration)
    }

    init(rawTitle: String, artist: String, author: String, album: String, duration: Double?) {
        var title = rawTitle
        var artist = artist
        if artist.isEmpty, let dash = title.firstRange(of: " - ") {
            artist = title[..<dash.lowerBound].trimmingCharacters(in: .whitespaces)
            title = String(title[dash.upperBound...])
        }
        title = title
            .replacing(/(?i)\s*[\(\[]\s*(?:official\s+)?(?:music\s+video|lyric\s+video|video|lyrics?|audio|visualizer|remaster(?:ed)?)\s*[\)\]]\s*/, with: " ")
            .split(whereSeparator: \.isWhitespace).joined(separator: " ")
            .trimmingCharacters(in: CharacterSet(charactersIn: " -"))
        self.init(title: title, artist: artist.isEmpty ? author : artist, album: album, duration: duration)
    }
}
