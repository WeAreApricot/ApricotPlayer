import AVFoundation

/// What a media file says about itself.
struct MediaMetadata: Sendable {
    var title: String?
    var tags = MediaTags()
    var duration: Double?
    var cover: Data?

    /// Unreadable or missing tags give empty values, because they never stop an import.
    @concurrent
    static func read(_ url: URL) async -> MediaMetadata {
        var result = MediaMetadata()
        let asset = AVURLAsset(url: url)
        if let seconds = try? await asset.load(.duration).seconds, seconds.isFinite, seconds > 0 { result.duration = seconds }
        for item in (try? await asset.load(.commonMetadata)) ?? [] {
            switch item.commonKey {
            case .commonKeyTitle: result.title = await text(item) ?? result.title
            case .commonKeyArtist: result.tags.artist = await text(item) ?? result.tags.artist
            case .commonKeyAlbumName: result.tags.album = await text(item) ?? result.tags.album
            case .commonKeyArtwork where result.cover == nil: result.cover = try? await item.load(.dataValue)
            default: continue
            }
        }
        for item in (try? await asset.load(.metadata)) ?? [] {
            let key = (item.key as? String)?.uppercased()
            switch (item.identifier, key) {
            case (.iTunesMetadataAlbumArtist?, _), (.id3MetadataBand?, _), (_, "ALBUMARTIST"?):
                result.tags.albumArtist = await text(item) ?? result.tags.albumArtist
            case (.iTunesMetadataUserGenre?, _), (.id3MetadataContentType?, _), (_, "GENRE"?):
                result.tags.genre = await text(item) ?? result.tags.genre
            case (.iTunesMetadataTrackNumber?, _), (.id3MetadataTrackNumber?, _), (_, "TRACKNUMBER"?):
                result.tags.number = await number(item) ?? result.tags.number
            case (.iTunesMetadataDiscNumber?, _), (.id3MetadataPartOfASet?, _), (_, "DISCNUMBER"?):
                result.tags.disc = await number(item) ?? result.tags.disc
            default: continue
            }
        }
        return result
    }

    private static func text(_ item: AVMetadataItem) async -> String? {
        let value = (try? await item.load(.stringValue))?.trimmingCharacters(in: .whitespacesAndNewlines)
        return value?.isEmpty == false ? value : nil
    }

    private static func number(_ item: AVMetadataItem) async -> Int? {
        if let value = await text(item), let number = position(in: value) { return number }
        return (try? await item.load(.dataValue)).flatMap(position)
    }

    /// "3" or "3/12".
    static func position(in text: String) -> Int? {
        text.split(separator: "/").first.flatMap { Int($0.trimmingCharacters(in: .whitespaces)) }.flatMap { $0 > 0 ? $0 : nil }
    }

    /// MPEG-4 stores the number in the second big-endian 16-bit field.
    static func position(in data: Data) -> Int? {
        guard data.count >= 4 else { return nil }
        let bytes = [UInt8](data.prefix(4))
        let value = Int(bytes[2]) << 8 | Int(bytes[3])
        return value > 0 ? value : nil
    }
}
