import AVFoundation

enum AudioExportFormat: String, CaseIterable, Identifiable, Sendable {
    case aac, alac, flac, wav, aiff

    var id: Self { self }

    var title: LocalizedStringResource {
        switch self {
        case .aac: "M4A, AAC"
        case .alac: "M4A, Apple Lossless"
        case .flac: "FLAC"
        case .wav: "WAV"
        case .aiff: "AIFF"
        }
    }

    var fileExtension: String {
        switch self {
        case .aac, .alac: "m4a"
        case .flac: "flac"
        case .wav: "wav"
        case .aiff: "aiff"
        }
    }

    /// The system writes no usual tags into WAV and AIFF.
    var keepsTags: Bool {
        switch self {
        case .aac, .alac, .flac: true
        case .wav, .aiff: false
        }
    }

    /// WAV and AIFF store their size in 32 bits.
    var maximumByteCount: Double? {
        switch self {
        case .wav, .aiff: 4_000_000_000
        case .aac, .alac, .flac: nil
        }
    }

    func sampleRate(forSource rate: Double) -> Double {
        switch self {
        case .aac: rate >= 48_000 ? 48_000 : 44_100
        case .alac, .flac, .wav, .aiff: rate
        }
    }

    func settings(sampleRate: Double, channels: Int, bitDepth: Int, quality: AudioExportQuality) -> [String: Any] {
        var settings: [String: Any] = [
            AVSampleRateKey: sampleRate,
            AVNumberOfChannelsKey: channels
        ]
        switch self {
        case .aac:
            settings[AVFormatIDKey] = kAudioFormatMPEG4AAC
            settings[AVEncoderBitRateKey] = quality.bitRatePerChannel * channels
        case .alac:
            settings[AVFormatIDKey] = kAudioFormatAppleLossless
            settings[AVEncoderBitDepthHintKey] = bitDepth
        case .flac:
            settings[AVFormatIDKey] = kAudioFormatFLAC
            settings[AVEncoderBitDepthHintKey] = bitDepth
        case .wav, .aiff:
            settings[AVFormatIDKey] = kAudioFormatLinearPCM
            settings[AVLinearPCMBitDepthKey] = bitDepth
            settings[AVLinearPCMIsFloatKey] = false
            settings[AVLinearPCMIsBigEndianKey] = self == .aiff
        }
        return settings
    }

    /// An upper bound, used to refuse work that cannot fit before it starts.
    func estimatedByteCount(seconds: Double, sampleRate: Double, channels: Int, bitDepth: Int, quality: AudioExportQuality) -> Double {
        switch self {
        case .aac: seconds * Double(quality.bitRatePerChannel * channels) / 8
        case .alac, .flac, .wav, .aiff: seconds * sampleRate * Double(channels * bitDepth) / 8
        }
    }
}
