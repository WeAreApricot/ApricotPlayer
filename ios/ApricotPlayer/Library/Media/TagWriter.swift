import AVFoundation

/// Writes tags into an MPEG-4 file. The new file is made and checked first, and only then takes the place of the old one.
enum TagWriter {
    enum Failure: LocalizedError {
        case unsupported, damaged, losesChapters

        var errorDescription: String? {
            switch self {
            case .unsupported: String(localized: "iOS za to obliko nima varnega zapisovanja oznak.")
            case .damaged: String(localized: "Oznak ni bilo mogoče zapisati. Datoteka je ostala nespremenjena.")
            case .losesChapters: String(localized: "Pri zapisu oznak bi se izgubila poglavja, zato je datoteka ostala nespremenjena.")
            }
        }
    }

    static func supports(_ url: URL) -> Bool { ["m4a", "m4b"].contains(url.pathExtension.lowercased()) }

    @concurrent
    static func write(title: String, artist: String, album: String, to url: URL) async throws {
        guard supports(url) else { throw Failure.unsupported }
        let source = AVURLAsset(url: url)
        let changed: [(AVMetadataIdentifier, AVMetadataKey, String)] = [
            (.iTunesMetadataSongName, .commonKeyTitle, title),
            (.iTunesMetadataArtist, .commonKeyArtist, artist),
            (.iTunesMetadataAlbum, .commonKeyAlbumName, album)
        ]
        let kept = try await source.load(.metadata).filter { item in !changed.contains { item.commonKey == $0.1 } }
        let added: [AVMetadataItem] = changed.filter { !$0.2.isEmpty }.map { identifier, _, value in
            let item = AVMutableMetadataItem()
            item.identifier = identifier
            item.value = value as NSString
            item.extendedLanguageTag = "und"
            return item
        }
        guard let session = AVAssetExportSession(asset: source, presetName: AVAssetExportPresetPassthrough) else { throw Failure.damaged }
        session.metadata = kept + added
        // Next to the original, so the replacement happens on one disk in one step.
        let copy = url.deletingLastPathComponent().appending(path: ".tags-\(UUID().uuidString).m4a")
        defer { try? FileManager.default.removeItem(at: copy) }
        do { try await session.export(to: copy, as: .m4a) } catch {
            try Task.checkCancellation()
            throw Failure.damaged
        }

        let result = AVURLAsset(url: copy)
        let (before, after) = try await (source.load(.duration).seconds, result.load(.duration).seconds)
        let sounds = try await (source.loadTracks(withMediaType: .audio).count, result.loadTracks(withMediaType: .audio).count)
        guard abs(before - after) < 0.1, sounds.0 == sounds.1, sounds.0 > 0 else { throw Failure.damaged }
        guard await FileInfo.chapterCount(of: source) == FileInfo.chapterCount(of: result) else { throw Failure.losesChapters }
        _ = try FileManager.default.replaceItemAt(url, withItemAt: copy)
    }
}
