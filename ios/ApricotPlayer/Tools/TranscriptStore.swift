import CryptoKit
import Foundation

/// Keeps one transcript per track, so it is there the next time the track is opened.
struct TranscriptStore: Sendable {
    var directory = ToolStorage.transcripts

    @concurrent
    func load(trackID: String, localFile: URL?) async throws -> [TranscriptCue]? {
        if let data = try? Data(contentsOf: file(for: trackID)) {
            return try TranscriptParser.parse(data)
        }
        guard let localFile else { return nil }
        for fileExtension in ["srt", "vtt"] {
            let sidecar = localFile.deletingPathExtension().appendingPathExtension(fileExtension)
            if let data = try? Data(contentsOf: sidecar), let cues = try? TranscriptParser.parse(data) {
                return cues
            }
        }
        return nil
    }

    @concurrent
    func importFile(_ url: URL, trackID: String) async throws -> [TranscriptCue] {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize ?? 0
        guard size <= 20_000_000 else { throw AudioToolError.invalidTranscript }
        let data = try Data(contentsOf: url)
        // Parse first. A wrong file must not replace a good transcript.
        let cues = try TranscriptParser.parse(data)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try data.write(to: file(for: trackID), options: .atomic)
        removeProgress(trackID: trackID)
        return cues
    }

    func remove(trackID: String) throws {
        removeProgress(trackID: trackID)
        let url = file(for: trackID)
        if FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) {
            try FileManager.default.removeItem(at: url)
        }
    }

    func file(for trackID: String) -> URL {
        let name = SHA256.hash(data: Data(trackID.utf8)).map { byte in
            (byte < 16 ? "0" : "") + String(byte, radix: 16)
        }.joined()
        return directory.appending(path: "\(name).transcript")
    }
}
