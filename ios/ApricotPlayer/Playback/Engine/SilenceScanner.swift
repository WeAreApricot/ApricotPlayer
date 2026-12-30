import AVFoundation

/// Finds pauses in a local recording ahead of the playing position.
enum SilenceScanner {
    /// Shorter pauses belong to normal speech.
    static let shortestPause = 0.6
    /// About -42 dB, below ordinary speech and above usual background noise.
    private static let threshold: Float = 0.008

    /// Returns the quiet parts between two times, in seconds of the recording.
    @concurrent
    static func pauses(in url: URL, from start: Double, to end: Double) async throws -> [ClosedRange<Double>] {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        guard let track = try await asset.loadTracks(withMediaType: .audio).first else { return [] }
        let reader = try AVAssetReader(asset: asset)
        reader.timeRange = CMTimeRange(
            start: CMTime(seconds: start, preferredTimescale: 600),
            end: CMTime(seconds: end, preferredTimescale: 600)
        )
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM,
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

        var pauses: [ClosedRange<Double>] = []
        var quietStart: Double?
        var position = start
        func close(at time: Double) {
            if let quietStart, time - quietStart >= shortestPause { pauses.append(quietStart...time) }
            quietStart = nil
        }
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            guard let format = buffer.formatDescription?.audioStreamBasicDescription, format.mSampleRate > 0 else { continue }
            let channels = max(Int(format.mChannelsPerFrame), 1)
            // Peaks of 10 ms are exact enough for a pause and cheap to compare.
            let block = max(Int(format.mSampleRate / 100), 1) * channels
            let first = buffer.presentationTimeStamp.seconds
            try buffer.withAudioBufferList { list, _ in
                for part in list {
                    let samples = UnsafeBufferPointer<Float>(part)
                    var index = 0
                    while index < samples.count {
                        let next = min(index + block, samples.count)
                        let isQuiet = samples[index..<next].allSatisfy { abs($0) < threshold }
                        position = first + Double(next / channels) / format.mSampleRate
                        let time = first + Double(index / channels) / format.mSampleRate
                        if !isQuiet { close(at: time) } else if quietStart == nil { quietStart = time }
                        index = next
                    }
                }
            }
        }
        if reader.status == .failed { throw reader.error ?? CocoaError(.fileReadUnknown) }
        close(at: position)
        return pauses
    }
}
