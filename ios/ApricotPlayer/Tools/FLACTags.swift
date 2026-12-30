import Foundation
import ImageIO

/// Adds tags and a cover to a FLAC file, which the system encoder writes without any.
enum FLACTags {
    private enum Block { static let padding: UInt8 = 1, comment: UInt8 = 4, picture: UInt8 = 6 }

    /// Copies the file with new tag blocks. The sound is copied byte for byte.
    static func write(title: String, tags: MediaTags, cover: Data?, from source: URL, to output: URL) throws {
        let input = try FileHandle(forReadingFrom: source)
        defer { try? input.close() }
        guard try input.read(upToCount: 4) == Data("fLaC".utf8) else { throw AudioToolError.unreadable }

        var blocks: [(type: UInt8, body: Data)] = []
        var isLast = false
        while !isLast {
            guard let header = try input.read(upToCount: 4), header.count == 4 else { throw AudioToolError.unreadable }
            let bytes = [UInt8](header)
            isLast = bytes[0] & 0x80 != 0
            let length = Int(bytes[1]) << 16 | Int(bytes[2]) << 8 | Int(bytes[3])
            let body = length == 0 ? Data() : try input.read(upToCount: length) ?? Data()
            guard body.count == length else { throw AudioToolError.unreadable }
            let type = bytes[0] & 0x7F
            if ![Block.padding, Block.comment, Block.picture].contains(type) { blocks.append((type, body)) }
        }
        blocks.append((Block.comment, comment(title: title, tags: tags)))
        if let cover, let picture = picture(cover) { blocks.append((Block.picture, picture)) }

        guard FileManager.default.createFile(atPath: output.path(percentEncoded: false), contents: Data("fLaC".utf8)) else {
            throw AudioToolError.renderFailed
        }
        let result = try FileHandle(forWritingTo: output)
        defer { try? result.close() }
        try result.seekToEnd()
        for (index, block) in blocks.enumerated() {
            let size = block.body.count
            try result.write(contentsOf: Data([
                block.type | (index == blocks.count - 1 ? 0x80 : 0),
                UInt8(truncatingIfNeeded: size >> 16), UInt8(truncatingIfNeeded: size >> 8), UInt8(truncatingIfNeeded: size)
            ]))
            try result.write(contentsOf: block.body)
        }
        while let chunk = try input.read(upToCount: 1_000_000), !chunk.isEmpty {
            try Task.checkCancellation()
            try result.write(contentsOf: chunk)
        }
    }

    private static func comment(title: String, tags: MediaTags) -> Data {
        let fields: [(String, String?)] = [
            ("TITLE", title), ("ARTIST", tags.artist), ("ALBUM", tags.album), ("ALBUMARTIST", tags.albumArtist),
            ("GENRE", tags.genre), ("TRACKNUMBER", tags.number.map(String.init)), ("DISCNUMBER", tags.disc.map(String.init))
        ]
        let lines = fields.compactMap { name, value in value.flatMap { $0.isEmpty ? nil : Data("\(name)=\($0)".utf8) } }
        let vendor = Data("ApricotPlayer".utf8)
        // This block alone stores its lengths in little-endian order.
        var data = little(vendor.count) + vendor + little(lines.count)
        for line in lines { data += little(line.count) + line }
        return data
    }

    private static func picture(_ cover: Data) -> Data? {
        // A block length has 24 bits.
        guard cover.count < 16_000_000, let source = CGImageSourceCreateWithData(cover as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any] else { return nil }
        let type = Data((cover.starts(with: [0x89, 0x50]) ? "image/png" : "image/jpeg").utf8)
        let width = properties[kCGImagePropertyPixelWidth] as? Int ?? 0
        let height = properties[kCGImagePropertyPixelHeight] as? Int ?? 0
        // 3 is the front cover. The description stays empty.
        return big(3) + big(type.count) + type + big(0) + big(width) + big(height) + big(24) + big(0) + big(cover.count) + cover
    }

    private static func little(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).littleEndian) { Data($0) } }
    private static func big(_ value: Int) -> Data { withUnsafeBytes(of: UInt32(value).bigEndian) { Data($0) } }
}
