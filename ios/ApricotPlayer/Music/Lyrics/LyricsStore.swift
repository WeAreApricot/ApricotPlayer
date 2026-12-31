import AVFoundation
import CryptoKit
import Foundation

/// Finds lyrics on the device and keeps those the listener imported or asked for.
struct LyricsStore: Sendable {
    static let limit = 512_000
    var directory = URL.applicationSupportDirectory.appending(path: "Lyrics", directoryHint: .isDirectory)

    /// Saved lyrics first, then a file beside the recording, then its tags. The network is never used.
    @concurrent
    func load(trackID: Track.ID, file recording: LocalFile?) async -> Lyrics? {
        if let data = try? Data(contentsOf: file(for: trackID)), let saved = try? JSONDecoder().decode(Lyrics.self, from: data) {
            return saved
        }
        // Lyrics of a whole album file do not belong to one of its songs.
        guard let recording, recording.segment == nil else { return nil }
        return await recording.withAccess {
            for url in Self.sidecars(of: recording.url) {
                if let text = Self.read(url) { return Lyrics(text: text, source: .sidecar) }
            }
            // Reading tags would download a file that is still in the cloud.
            guard let values = try? recording.url.resourceValues(forKeys: CloudFile.keys), !CloudFile.isRemote(values) else { return nil }
            return await Self.embedded(in: recording.url).map { Lyrics(text: $0, source: .embedded) }
        }
    }

    @concurrent
    func importFile(_ url: URL, trackID: Track.ID) async throws -> Lyrics {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        // Read first. A wrong file must not replace good lyrics.
        guard let text = Self.read(url) else { throw LyricsError.empty }
        let lyrics = Lyrics(text: text, source: .imported)
        try save(lyrics, trackID: trackID)
        return lyrics
    }

    func save(_ lyrics: Lyrics, trackID: Track.ID) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try JSONEncoder().encode(lyrics).write(to: file(for: trackID), options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
    }

    func remove(trackID: Track.ID) throws {
        let url = file(for: trackID)
        guard FileManager.default.fileExists(atPath: url.path(percentEncoded: false)) else { return }
        try FileManager.default.removeItem(at: url)
    }

    /// An imported recording gets a new name, so its lyrics must come along. Returns the copy.
    static func copySidecar(of source: URL, to recording: URL) -> URL? {
        guard let sidecar = sidecars(of: source).first(where: { read($0) != nil }) else { return nil }
        let copy = recording.deletingPathExtension().appendingPathExtension(sidecar.pathExtension)
        do {
            try FileManager.default.copyItem(at: sidecar, to: copy)
            return copy
        } catch {
            return nil
        }
    }

    private static func sidecars(of recording: URL) -> [URL] {
        let base = recording.deletingPathExtension()
        return [
            base.appendingPathExtension("lrc"), base.appendingPathExtension("txt"),
            base.deletingLastPathComponent().appending(component: base.lastPathComponent + ".lyrics.txt")
        ]
    }

    private static func read(_ url: URL) -> String? {
        guard let values = try? url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]), values.isRegularFile == true,
              (values.fileSize ?? 0) <= limit, let data = try? Data(contentsOf: url), data.count <= limit,
              let text = TranscriptParser.decode(data), !LyricsParser.parse(text).isEmpty else { return nil }
        return text
    }

    private static func embedded(in file: URL) async -> String? {
        for item in (try? await AVURLAsset(url: file).load(.metadata)) ?? [] {
            var name = item.key as? String ?? ""
            if name == "TXXX" || name == "TXX" {
                name = (try? await item.load(.extraAttributes))?[.info] as? String ?? ""
            }
            let isLyrics = item.identifier == .id3MetadataUnsynchronizedLyric || item.identifier == .iTunesMetadataLyrics
                || ["lyrics", "unsyncedlyrics", "syncedlyrics"].contains(name.lowercased())
            if isLyrics, let text = try? await item.load(.stringValue), !LyricsParser.parse(text).isEmpty { return text }
        }
        return nil
    }

    private func file(for trackID: Track.ID) -> URL {
        // The id can be an address, which must not become a file name.
        let name = SHA256.hash(data: Data(trackID.utf8)).map { ($0 < 16 ? "0" : "") + String($0, radix: 16) }.joined()
        return directory.appending(path: "\(name).json")
    }
}
