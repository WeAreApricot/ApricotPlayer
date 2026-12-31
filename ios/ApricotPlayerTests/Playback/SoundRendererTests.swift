import AVFoundation
import Testing
@testable import ApricotPlayer

/// The filter itself, fed directly with samples and without a player.
struct SoundRendererTests {
    private static let rate = 44_100.0

    private static func gains(_ changes: [Int: Double]) -> [Double] {
        var gains = PlaybackSound.flatGains
        for (index, gain) in changes { gains[index] = gain }
        return gains
    }

    private static func tone(_ frequency: Double, level: Double, seconds: Double = 1) -> [Float] {
        (0..<Int(rate * seconds)).map { Float(sin(2 * .pi * frequency * Double($0) / rate) * level) }
    }

    /// Runs separate channels through the renderer in blocks of an uneven size.
    private static func render(
        _ channels: [[Float]], with processor: AudioProcessor, interleaved: Bool = false,
        midway: (() -> Void)? = nil
    ) throws -> [[Float]] {
        let layout = try #require(AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: AVAudioChannelCount(channels.count), interleaved: interleaved
        ))
        let renderer = SoundRenderer(processor: processor)
        renderer.prepare(layout.streamDescription.pointee)
        var output = channels
        var start = 0
        var midway = midway
        while start < channels[0].count {
            let count = min(1_000, channels[0].count - start)
            if start >= channels[0].count / 2 {
                midway?()
                midway = nil
            }
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: layout, frameCapacity: AVAudioFrameCount(count)))
            buffer.frameLength = AVAudioFrameCount(count)
            let data = try #require(buffer.floatChannelData)
            for channel in channels.indices {
                for frame in 0..<count { data[channel][frame * buffer.stride] = channels[channel][start + frame] }
            }
            renderer.render(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList), frames: count)
            for channel in channels.indices {
                for frame in 0..<count { output[channel][start + frame] = data[channel][frame * buffer.stride] }
            }
            start += count
        }
        return output
    }

    /// Level of the second half, after the filter has settled.
    private static func decibels(_ output: [Float], against input: [Float]) -> Double {
        func power(_ samples: [Float]) -> Double {
            samples.suffix(samples.count / 2).reduce(0) { $0 + Double($1) * Double($1) }
        }
        return 10 * log10(power(output) / power(input))
    }

    @Test func neutralSettingsLeaveSamplesUntouched() throws {
        let input = Self.tone(1_000, level: 1)
        #expect(try Self.render([input], with: AudioProcessor(gain: 1)) == [input])
    }

    @Test(arguments: [false, true])
    func bandChangesOnlyItsRange(interleaved: Bool) throws {
        let processor = AudioProcessor(gain: 1)
        processor.setSound(gains: Self.gains([8: -12]), replayGain: 0)
        let middle = Self.tone(1_000, level: 0.5)
        let low = Self.tone(100, level: 0.5)
        let output = try Self.render([middle, low], with: processor, interleaved: interleaved)
        #expect(abs(Self.decibels(output[0], against: middle) + 12) < 0.1)
        #expect(abs(Self.decibels(output[1], against: low)) < 0.1)
    }

    @Test func channelsDoNotLeakIntoEachOther() throws {
        let processor = AudioProcessor(gain: 1)
        processor.setSound(gains: EqualizerPreset.bass.gains, replayGain: 0)
        let input = Self.tone(63, level: 0.9)
        let silence = [Float](repeating: 0, count: input.count)
        let output = try Self.render([input, silence], with: processor)
        #expect(output[1] == silence)
        #expect(output[0] != input)
    }

    @Test func boostKeepsHeadroomEvenWhenBandsOverlap() throws {
        let gains = [Double](repeating: 12, count: SoundParameters.bandCount)
        #expect(EqualizerFilter.peakBoost(of: gains) > 12)
        let processor = AudioProcessor(gain: 1)
        processor.setSound(gains: gains, replayGain: 0)
        for frequency in [40.0, 1_000, 9_000] {
            let output = try Self.render([Self.tone(frequency, level: 1)], with: processor)
            #expect(output[0].allSatisfy { abs($0) <= 1 })
        }
    }

    @Test func limiterHoldsExcessiveLevelBelowFullScale() throws {
        let processor = AudioProcessor(gain: 1)
        processor.setSound(gains: PlaybackSound.flatGains, replayGain: 12)
        let output = try Self.render([Self.tone(440, level: 0.9)], with: processor)
        #expect(output[0].allSatisfy { abs($0) < 1 })
    }

    @Test(arguments: [EqualizerPreset.speech, .bass, .night])
    func changeDuringPlaybackHasNoClick(preset: EqualizerPreset) throws {
        let processor = AudioProcessor(gain: 1)
        let input = Self.tone(200, level: 0.5)
        let output = try Self.render([input], with: processor) {
            processor.setSound(gains: preset.gains, replayGain: -6)
        }[0]
        let largestStep = zip(input, input.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(zip(output, output.dropFirst()).allSatisfy { abs($1 - $0) <= largestStep * 1.1 })
        #expect(output.last != input.last)
    }

    @Test func damagedSampleDoesNotSilenceTheRest() throws {
        let processor = AudioProcessor(gain: 1)
        processor.setSound(gains: EqualizerPreset.night.gains, replayGain: 0)
        var input = Self.tone(1_000, level: 0.5)
        input[100] = .nan
        input[200] = .infinity
        let output = try Self.render([input], with: processor)[0]
        #expect(output.allSatisfy { $0.isFinite })
        #expect(output.suffix(1_000).contains { abs($0) > 0.1 })
    }

    @Test(arguments: [8_000.0, 22_050, 48_000, 192_000])
    func everyBandIsStable(sampleRate: Double) {
        for frequency in AudioEffects.frequencies {
            for gain in [-12.0, 12] {
                let filter = EqualizerFilter(frequency: frequency, gain: gain, sampleRate: sampleRate)
                #expect(abs(filter.a2) < 1)
                #expect(abs(filter.a1) < 1 + filter.a2)
            }
        }
    }

    /// The real system tap, read offline so that nothing is played.
    @Test func systemTapAppliesTheEqualizer() async throws {
        let url = URL.temporaryDirectory.appending(path: "tap-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        let input = Self.tone(1_000, level: 0.5)
        try Self.write(input, to: url)

        let processor = AudioProcessor(gain: 1)
        processor.setSound(gains: Self.gains([8: -12]), replayGain: 0)
        let asset = AVURLAsset(url: url)
        let tracks = try await asset.loadTracks(withMediaType: .audio)
        let reader = try AVAssetReader(asset: asset)
        let mixed = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false, AVLinearPCMIsBigEndianKey: false, AVNumberOfChannelsKey: 1
        ])
        mixed.audioMix = processor.makeMix(for: tracks)
        reader.add(mixed)
        #expect(reader.startReading())
        var output: [Float] = []
        while let sample = mixed.copyNextSampleBuffer() {
            guard let block = sample.dataBuffer else { continue }
            output += try block.dataBytes().withUnsafeBytes { Array($0.bindMemory(to: Float.self)) }
        }
        #expect(reader.status == .completed)
        #expect(abs(output.count - input.count) < 100)
        #expect(abs(Self.decibels(output, against: input) + 12) < 0.3)
    }

    private static func write(_ samples: [Float], to url: URL) throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: rate, channels: 1))
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: rate, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16
        ])
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(samples.count)))
        buffer.frameLength = AVAudioFrameCount(samples.count)
        let data = try #require(buffer.floatChannelData)
        for (index, sample) in samples.enumerated() { data[0][index] = sample }
        try file.write(from: buffer)
    }
}
