import AVFoundation
import CoreMedia

/// Tags of an MPEG-4 file.
enum TagItems {
    static func make(title: String, tags: MediaTags, cover: Data?) -> [AVMetadataItem] {
        let texts: [(AVMetadataIdentifier, String?)] = [
            (.iTunesMetadataSongName, title), (.iTunesMetadataArtist, tags.artist), (.iTunesMetadataAlbum, tags.album),
            (.iTunesMetadataAlbumArtist, tags.albumArtist), (.iTunesMetadataUserGenre, tags.genre)
        ]
        var items: [AVMetadataItem] = texts.compactMap { identifier, text in
            guard let text, !text.isEmpty else { return nil }
            return item(identifier, text as NSString, type: kCMMetadataBaseDataType_UTF8)
        }
        if let number = tags.number { items.append(item(.iTunesMetadataTrackNumber, position(number, length: 8), type: kCMMetadataBaseDataType_RawData)) }
        if let disc = tags.disc { items.append(item(.iTunesMetadataDiscNumber, position(disc, length: 6), type: kCMMetadataBaseDataType_RawData)) }
        if let cover {
            let type = cover.starts(with: [0x89, 0x50]) ? kCMMetadataBaseDataType_PNG : kCMMetadataBaseDataType_JPEG
            items.append(item(.iTunesMetadataCoverArt, cover as NSData, type: type))
        }
        return items
    }

    private static func item(_ identifier: AVMetadataIdentifier, _ value: any NSCopying & NSObjectProtocol, type: CFString) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value
        item.dataType = type as String
        item.extendedLanguageTag = "und"
        return item
    }

    /// The number is the second big-endian 16-bit field. The total after it stays unknown.
    private static func position(_ number: Int, length: Int) -> NSData {
        var bytes = [UInt8](repeating: 0, count: length)
        bytes[2] = UInt8(truncatingIfNeeded: number >> 8)
        bytes[3] = UInt8(truncatingIfNeeded: number)
        return Data(bytes) as NSData
    }
}
