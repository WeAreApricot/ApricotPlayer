import AVFoundation

/// Measures local files away from the main actor. Only three short parts of a file are decoded.
enum TempoAnalyzer {
    private static let sectionSeconds = 12.0

    @concurrent
    static func measure(_ file: LocalFile) async throws -> TempoMeasurement {
        try await file.withAccess { try await measure(file.url, segment: file.segment) }
    }

    private static func measure(_ url: URL, segment: MediaSegment?) async throws -> TempoMeasurement {
        let asset = AVURLAsset(url: url)
        var result = TempoMeasurement(fileDate: fileDate(url))
        // The tag of a whole album says nothing about one of its songs.
        if segment == nil { result.named = await TempoTag.read(asset) }
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return result }
        let whole = try await asset.load(.duration).seconds
        let origin = segment?.start ?? 0
        let duration = min(segment?.end ?? whole, whole) - origin
        guard duration.isFinite, duration > 0 else { return result }
        result.sections = try [0.25, 0.5, 0.75].map { part in
            let start = min(max(duration * part - sectionSeconds / 2, 0), max(duration - sectionSeconds, 0))
            return TempoEstimator.tempo(of: try samples(of: track, in: asset, from: origin + start))
        }
        return result
    }

    static func fileDate(_ url: URL) -> Date? {
        // A URL remembers its values, and the file may have been replaced since.
        var url = url
        url.removeAllCachedResourceValues()
        return try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
    }

    private static func samples(of track: AVAssetTrack, in asset: AVAsset, from start: Double) throws -> [Float] {
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            duration: CMTime(seconds: sectionSeconds, preferredTimescale: 600)
        )
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: TempoEstimator.sampleRate,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { return [] }
        reader.add(output)
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        defer { reader.cancelReading() }

        var mono: [Float] = []
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            let channels = max(Int(buffer.formatDescription?.audioStreamBasicDescription?.mChannelsPerFrame ?? 1), 1)
            try buffer.withAudioBufferList { list, _ in
                for part in list {
                    let samples = UnsafeBufferPointer<Float>(part)
                    for frame in stride(from: 0, through: samples.count - channels, by: channels) {
                        var sum: Float = 0
                        for channel in 0..<channels { sum += samples[frame + channel] }
                        mono.append(sum / Float(channels))
                    }
                }
            }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadUnknown) }
        return mono
    }
}
