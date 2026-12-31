import AVFoundation
import UniformTypeIdentifiers

enum VaultAudioFormat {
    private static let audio: Set<String> = ["aac", "flac", "m4a", "m4b", "mp3", "ogg", "opus", "wav", "wma"]
    private static let alwaysPlayable: Set<String> = ["aac", "flac", "m4a", "m4b", "mp3", "wav"]

    static func isAudio(_ fileExtension: String) -> Bool {
        audio.contains(fileExtension.lowercased())
    }

    static func isPlayable(_ fileExtension: String) -> Bool {
        let fileExtension = fileExtension.lowercased()
        if alwaysPlayable.contains(fileExtension) { return true }
        guard isAudio(fileExtension), let type = UTType(filenameExtension: fileExtension) else { return false }
        return AVURLAsset.audiovisualContentTypes.contains(type)
    }

    /// The extension of a single file, from its name or else its content type.
    static func fileExtension(name: String?, contentType: String?) -> String? {
        if let name {
            let value = (name as NSString).pathExtension.lowercased()
            if isAudio(value) { return value }
        }
        return switch contentType?.lowercased() {
        case "audio/mpeg", "audio/mp3": "mp3"
        case "audio/mp4", "audio/x-m4a", "audio/m4a": "m4a"
        case "audio/aac": "aac"
        case "audio/flac", "audio/x-flac": "flac"
        case "audio/wav", "audio/x-wav": "wav"
        default: nil
        }
    }

    /// The extension from the first bytes, when neither the name nor the type of a file helps.
    static func fileExtension(start: Data) -> String? {
        let bytes = [UInt8](start.prefix(12))
        guard bytes.count >= 4 else { return nil }
        if bytes.starts(with: Array("ID3".utf8)) { return "mp3" }
        if bytes.starts(with: Array("fLaC".utf8)) { return "flac" }
        if bytes.starts(with: Array("RIFF".utf8)) { return "wav" }
        if bytes.starts(with: Array("OggS".utf8)) { return "ogg" }
        if bytes.count >= 8, Array(bytes[4..<8]) == Array("ftyp".utf8) { return "m4a" }
        guard bytes[0] == 0xff, bytes[1] & 0xe0 == 0xe0 else { return nil }
        // Layer zero is reserved in MPEG audio and marks AAC.
        return bytes[1] & 0x06 == 0 ? "aac" : "mp3"
    }
}
