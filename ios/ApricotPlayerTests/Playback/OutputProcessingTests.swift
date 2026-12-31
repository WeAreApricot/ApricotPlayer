import AVFoundation
import Testing
@testable import ApricotPlayer

/// Pitch, balance, mono and even volume, measured on generated tones without playing them.
struct OutputProcessingTests {
    private static let rate = 44_100.0

    private static func tone(_ frequency: Double, level: Double, seconds: Double = 2) -> [Float] {
        (0..<Int(rate * seconds)).map { Float(sin(2 * .pi * frequency * Double($0) / rate) * level) }
    }

    private static func processor(gain: Float = 1, _ edit: (inout PlaybackSound) -> Void) -> AudioProcessor {
        var sound = PlaybackSound()
        edit(&sound)
        let processor = AudioProcessor(gain: gain)
        processor.setOutput(sound)
        return processor
    }

    private static func render(
        _ channels: [[Float]], with processor: AudioProcessor, interleaved: Bool = false, midway: (() -> Void)? = nil
    ) throws -> [[Float]] {
        let format = try #require(AVAudioFormat(
            commonFormat: .pcmFormatFloat32, sampleRate: rate, channels: AVAudioChannelCount(channels.count), interleaved: interleaved
        ))
        let renderer = SoundRenderer(processor: processor)
        // Larger blocks than announced must work too.
        renderer.prepare(format.streamDescription.pointee, maximumFrames: 512)
        var output = channels
        var start = 0
        var midway = midway
        while start < channels[0].count {
            let count = min(1_000, channels[0].count - start)
            if start >= channels[0].count / 2 {
                midway?()
                midway = nil
            }
            let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(count)))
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

    @Test(arguments: [(-12, false), (-5, true), (1, false), (4, true), (12, false)])
    func pitchMovesToneAndKeepsLevel(semitones: Int, interleaved: Bool) throws {
        let left = Self.tone(440, level: 0.5)
        let right = Self.tone(1_000, level: 0.25)
        let output = try Self.render([left, right], with: Self.processor { $0.pitch = semitones }, interleaved: interleaved)
        let ratio = pow(2, Double(semitones) / 12)
        for (channel, original) in zip(output, [(440.0, 0.5), (1_000.0, 0.25)]) {
            let settled = channel.suffix(channel.count / 2)
            let wanted = PlaybackFixture.level(of: original.0 * ratio, in: settled, rate: Self.rate)
            // Within one decibel of the original, which is gone, and with nothing else added.
            #expect(abs(20 * log10(wanted / original.1)) < 1)
            #expect(PlaybackFixture.level(of: original.0, in: settled, rate: Self.rate) < original.1 * 0.003)
            let rest = max(pow(PlaybackFixture.rootMeanSquare(settled), 2) - wanted * wanted / 2, 0).squareRoot()
            #expect(20 * log10(rest / (wanted / 2.squareRoot()) + 1e-9) < -20)
        }
    }

    @Test func pitchWorksWithEqualizerReplayGainAndBoost() throws {
        var gains = PlaybackSound.flatGains
        gains[8] = -12
        let input = Self.tone(500, level: 0.2)
        let processor = Self.processor(gain: 2) { $0.pitch = 12 }
        processor.setSound(gains: gains, replayGain: -3)
        let output = try Self.render([input], with: processor)[0]
        // An octave higher the tone meets the 1000 Hz band: -12 dB, ReplayGain -3 dB and boost +6 dB.
        let level = PlaybackFixture.level(of: 1_000, in: output.suffix(output.count / 2), rate: Self.rate)
        #expect(abs(20 * log10(level / 0.2) + 9) < 1)
    }

    @Test func pitchTurnedOnAndOffReturnsToOriginalSamples() throws {
        let input = Self.tone(440, level: 0.5)
        let processor = Self.processor { $0.pitch = 3 }
        let output = try Self.render([input], with: processor) { processor.setOutput(PlaybackSound()) }[0]
        #expect(output.suffix(20_000) == input.suffix(20_000))
        // One change of level per sample is never larger than the tone itself makes.
        let largest = zip(input, input.dropFirst()).map { abs($1 - $0) }.max() ?? 0
        #expect(zip(output.dropFirst(10_000), output.dropFirst(10_001)).allSatisfy { abs($1 - $0) < largest * 2.5 })
    }

    @Test func jumpDoesNotLetOldSoundThrough() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        let renderer = SoundRenderer(processor: Self.processor { $0.pitch = 5 })
        renderer.prepare(format.streamDescription.pointee, maximumFrames: 1_024)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_024))
        buffer.frameLength = 1_024
        let data = try #require(buffer.floatChannelData)[0]
        for _ in 0..<40 {
            for frame in 0..<1_024 { data[frame] = Float.random(in: -0.5...0.5) }
            renderer.render(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList), frames: 1_024)
        }
        renderer.reset()
        var loudest: Float = 0
        for _ in 0..<20 {
            for frame in 0..<1_024 { data[frame] = 0 }
            renderer.render(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList), frames: 1_024)
            for frame in 0..<1_024 { loudest = max(loudest, abs(data[frame])) }
        }
        #expect(loudest < 0.01)
    }

    @Test func pitchTurnedOnAgainDoesNotRepeatEarlierSound() throws {
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 1))
        let processor = Self.processor { $0.pitch = 5 }
        let renderer = SoundRenderer(processor: processor)
        renderer.prepare(format.streamDescription.pointee, maximumFrames: 1_024)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: 1_024))
        buffer.frameLength = 1_024
        let data = try #require(buffer.floatChannelData)[0]
        func loudest(blocks: Int, noise: ClosedRange<Float>) -> Float {
            var loudest: Float = 0
            for _ in 0..<blocks {
                for frame in 0..<1_024 { data[frame] = Float.random(in: noise) }
                renderer.render(UnsafeMutableAudioBufferListPointer(buffer.mutableAudioBufferList), frames: 1_024)
                for frame in 0..<1_024 { loudest = max(loudest, abs(data[frame])) }
            }
            return loudest
        }
        #expect(loudest(blocks: 40, noise: -0.5...0.5) > 0.1)
        processor.setOutput(PlaybackSound())
        #expect(loudest(blocks: 40, noise: -0.5...0.5) > 0.1)
        #expect(loudest(blocks: 20, noise: 0...0) == 0)
        var sound = PlaybackSound()
        sound.pitch = 5
        processor.setOutput(sound)
        #expect(loudest(blocks: 20, noise: 0...0) < 0.01)
        // The shifted sound itself must still come through.
        #expect(loudest(blocks: 20, noise: -0.5...0.5) > 0.1)
    }

    @Test(arguments: [false, true])
    func balanceAndMono(interleaved: Bool) throws {
        let left = Self.tone(440, level: 0.6)
        let right = Self.tone(1_000, level: 0.4)
        let moved = try Self.render([left, right], with: Self.processor { $0.balance = 40 }, interleaved: interleaved)
        #expect(zip(moved[0], left).allSatisfy { abs($0 - $1 * 0.6) < 0.0001 })
        #expect(moved[1] == right)
        let mono = try Self.render([left, right], with: Self.processor { $0.isMono = true }, interleaved: interleaved)
        #expect(zip(mono[0], mono[1]).allSatisfy { abs($0 - $1) < 0.0001 })
        #expect(abs(PlaybackFixture.level(of: 440, in: mono[1][...], rate: Self.rate) - 0.3) < 0.01)
    }

    @Test func evenVolumeBringsQuietAndLoudCloser() throws {
        func settled(_ level: Double) throws -> Double {
            let output = try Self.render([Self.tone(440, level: level, seconds: 8)], with: Self.processor { $0.evensVolume = true })[0]
            #expect(output.allSatisfy { abs($0) <= 1 })
            return PlaybackFixture.rootMeanSquare(output.suffix(Int(Self.rate)))
        }
        // Originally 24 decibels apart.
        let difference = 20 * log10(try settled(0.9) / settled(0.057))
        #expect(abs(difference) < 1.5)
        // Background noise stays quiet.
        #expect(try settled(0.002) < 0.003)
    }

    @Test func loudPassageAfterQuietOneStaysBelowFullScale() throws {
        let input = Self.tone(440, level: 0.03, seconds: 4) + Self.tone(440, level: 1, seconds: 1)
        let output = try Self.render([input], with: Self.processor { $0.evensVolume = true })[0]
        #expect(output.allSatisfy { abs($0) <= 0.991 })
    }
}
