import Foundation
import UniformTypeIdentifiers

/// Recognises downloaded content from its first bytes. AVFoundation relies on the file extension,
/// while podcast addresses often have none, or a misleading one.
enum DownloadFileType: Equatable, Sendable {
    case media(fileExtension: String)
    case hlsPlaylist
    case notMedia

    static let headerLength = 2048

    init(header: Data, mimeType: String? = nil, url: URL? = nil) {
        let bytes = [UInt8](header)
        guard bytes.isEmpty == false else {
            self = .notMedia
            return
        }
        if let known = Self.signature(bytes, url: url) {
            self = .media(fileExtension: known)
            return
        }
        let text = String(decoding: bytes, as: UTF8.self)
            .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{FEFF}")))
        if text.hasPrefix("#EXTM3U") {
            self = text.contains("#EXT-X-") ? .hlsPlaylist : .notMedia
            return
        }
        if text.isEmpty || ["<", "{", "["].contains(where: text.hasPrefix) {
            self = .notMedia
            return
        }
        // Unknown bytes keep the declared type. Playability is checked separately.
        self = .media(fileExtension: Self.declaredExtension(mimeType: mimeType, url: url) ?? "mp3")
    }

    private static func signature(_ bytes: [UInt8], url: URL?) -> String? {
        func matches(_ text: String, at offset: Int = 0) -> Bool {
            bytes.dropFirst(offset).starts(with: Array(text.utf8))
        }
        if matches("ID3") { return "mp3" }
        if matches("fLaC") { return "flac" }
        if matches("OggS") { return "ogg" }
        if matches("caff") { return "caf" }
        if matches("RIFF"), matches("WAVE", at: 8) { return "wav" }
        if matches("FORM"), matches("AIF", at: 8) { return "aiff" }
        if matches("ftyp", at: 4) {
            let declared = url?.pathExtension.lowercased() ?? ""
            if ["m4a", "m4b", "mp4", "m4v", "mov"].contains(declared) { return declared }
            return matches("M4A", at: 8) || matches("M4B", at: 8) ? "m4a" : "mp4"
        }
        if bytes.count > 1, bytes[0] == 0xFF, bytes[1] & 0xE0 == 0xE0 {
            return bytes[1] & 0xF6 == 0xF0 ? "aac" : "mp3"
        }
        return nil
    }

    private static func declaredExtension(mimeType: String?, url: URL?) -> String? {
        if let mimeType, let type = UTType(mimeType: mimeType), type.conforms(to: .audiovisualContent) {
            return type.preferredFilenameExtension
        }
        if let suffix = url?.pathExtension, let type = UTType(filenameExtension: suffix),
           type.conforms(to: .audiovisualContent) {
            return suffix.lowercased()
        }
        return nil
    }
}
