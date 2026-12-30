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
}
