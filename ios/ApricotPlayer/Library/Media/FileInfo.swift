import AVFoundation
import UniformTypeIdentifiers

/// Technical details of a media file.
struct FileInfo: Equatable, Sendable {
    var name: String
    var byteCount: Int
    var kind: String
    var codec: String?
    var bitRate: Double?
    var sampleRate: Double?
    var channels: Int?
    var duration: Double?
    var chapterCount = 0

    @concurrent
    static func read(_ file: LocalFile) async throws -> FileInfo {
        try await file.withAccess {
            let values = try file.url.resourceValues(forKeys: [.fileSizeKey, .contentTypeKey])
            var info = FileInfo(
                name: file.url.lastPathComponent, byteCount: values.fileSize ?? 0,
                kind: values.contentType?.localizedDescription ?? file.url.pathExtension.uppercased()
            )
            let asset = AVURLAsset(url: file.url)
            info.duration = (try? await asset.load(.duration).seconds).flatMap { $0.isFinite && $0 > 0 ? $0 : nil }
            info.chapterCount = await chapterCount(of: asset)
            guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return info }
            if let rate = try? await track.load(.estimatedDataRate), rate > 0 { info.bitRate = Double(rate) }
            if let format = try? await track.load(.formatDescriptions).first {
                info.codec = codecName(CMFormatDescriptionGetMediaSubType(format))
                if let stream = CMAudioFormatDescriptionGetStreamBasicDescription(format)?.pointee {
                    info.sampleRate = stream.mSampleRate
                    info.channels = Int(stream.mChannelsPerFrame)
                }
            }
            return info
        }
    }

    static func chapterCount(of asset: AVAsset) async -> Int {
        (try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: Locale.preferredLanguages).count) ?? 0
    }

    private static func codecName(_ code: FourCharCode) -> String {
        switch code {
        case kAudioFormatMPEG4AAC: "AAC"
        case kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2: "HE-AAC"
        case kAudioFormatMPEGLayer3: "MP3"
        case kAudioFormatAppleLossless: "Apple Lossless"
        case kAudioFormatFLAC: "FLAC"
        case kAudioFormatOpus: "Opus"
        case kAudioFormatLinearPCM: "PCM"
        case kAudioFormatAC3: "AC-3"
        case kAudioFormatEnhancedAC3: "E-AC-3"
        default:
            String(decoding: [24, 16, 8, 0].map { UInt8(truncatingIfNeeded: code >> $0) }, as: UTF8.self)
                .trimmingCharacters(in: .whitespaces).uppercased()
        }
    }
}
