import AVFoundation
import Testing
@testable import ApricotPlayer

/// Exports real audio and measures the result.
final class AudioExporterTests {
    private let folder = URL.temporaryDirectory.appending(path: "tools-\(UUID().uuidString)", directoryHint: .isDirectory)

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test(arguments: AudioExportFormat.allCases, AudioExportQuality.allCases)
    func convertsWithoutTouchingTheSource(format: AudioExportFormat, quality: AudioExportQuality) async throws {
        for (rate, channels) in [(8_000.0, 1), (44_100.0, 2), (96_000.0, 2)] {
            let source = try makeTone(name: "in-\(Int(rate))", seconds: 2, sampleRate: rate, channels: channels)
            let before = try Data(contentsOf: source)
            let result = try await AudioExporter.export(request(source, format: format, quality: quality))
            let samples = try read(result)
            #expect(result.pathExtension == format.fileExtension)
            #expect(abs(samples.seconds - 2) < 0.06)
            #expect(abs(frequency(samples) - 440) < 5)
            let level = peak(samples)
            #expect(abs(level - 0.25) < 0.04, "\(Int(rate)) Hz")
            #expect(try Data(contentsOf: source) == before)
        }
    }

    @Test func cutsExactlyTheChosenPart() async throws {
        // Silence, then a tone from one second onwards.
        let source = try makeTone(name: "clip", seconds: 3, silence: 1)
        var clip = request(source, format: .wav)
        clip.start = 0.75
        clip.end = 1.5
        let samples = try read(try await AudioExporter.export(clip))
        #expect(samples.values.count == 33_075)
        let onset = try #require(samples.values.firstIndex { abs($0) > 0.02 })
        #expect(abs(Double(onset) / 44_100 - 0.25) < 0.002)
    }

    @Test(arguments: [(-1.0, 1.0), (1.0, 1.0), (2.0, 1.0), (5.0, 6.0)])
    func rejectsInvalidRanges(start: Double, end: Double) async throws {
        var clip = request(try makeTone(name: "range", seconds: 2), format: .wav)
        clip.start = start
        clip.end = end
        await #expect(throws: AudioToolError.invalidRange) { try await AudioExporter.export(clip) }
        #expect(!FileManager.default.fileExists(atPath: clip.directory.path()))
    }

    @Test func tempoChangesLengthButNotPitch() async throws {
        var fast = request(try makeTone(name: "tempo", seconds: 4), format: .wav)
        fast.effects.tempo = 2
        let samples = try read(try await AudioExporter.export(fast))
        #expect(abs(samples.seconds - 2) < 0.01)
        #expect(abs(frequency(samples) - 440) < 8)
    }

    @Test func pitchChangesFrequencyButNotLengthOrTiming() async throws {
        var high = request(try makeTone(name: "pitch", seconds: 4, silence: 1), format: .wav)
        high.effects.semitones = 12
        let samples = try read(try await AudioExporter.export(high))
        #expect(abs(samples.seconds - 4) < 0.01)
        let onset = try #require(samples.values.firstIndex { abs($0) > 0.12 })
        #expect(abs(Double(onset) / 44_100 - 1) < 0.06)
        let tone = (values: Array(samples.values[66_150..<154_350]), rate: samples.rate, seconds: 2.0)
        #expect(abs(frequency(tone) - 880) < 12)
    }

    @Test func equalizerBoostsItsBandAndPreventsClipping() async throws {
        let source = try makeTone(name: "eq", seconds: 2, frequency: 1_000)
        var boosted = request(source, format: .wav)
        boosted.effects.gains[8] = 6
        boosted.effects.preventsClipping = false
        let raised = peak(try read(try await AudioExporter.export(boosted)))
        #expect(abs(raised - 0.5) < 0.05)
        boosted.effects.preventsClipping = true
        let protected = peak(try read(try await AudioExporter.export(boosted)))
        #expect(abs(protected - 0.25) < 0.03)
    }

    @Test func surroundKeepsTheCentreChannel() async throws {
        let source = try makeSurroundCentre()
        let samples = try read(try await AudioExporter.export(request(source, format: .wav)))
        let level = peak(samples)
        #expect(level > 0.15 && level < 0.27)
    }

    @Test func cancellingLeavesNoResult() async throws {
        let export = request(try makeTone(name: "cancel", seconds: 60), format: .flac)
        let task = Task { try await AudioExporter.export(export) }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: export.directory.path()))
    }

    @Test func unreadableFilesHaveAClearError() async throws {
        let file = folder.appending(path: "bad.mp3")
        try Data("ni zvok".utf8).write(to: file)
        await #expect(throws: AudioToolError.unreadable) { try await AudioExporter.export(self.request(file, format: .aac)) }
    }

    @Test func exportsTheSoundOfAMovie() async throws {
        let audio = try await AudioExporter.export(request(try makeTone(name: "movie", seconds: 2), format: .aac))
        let movie = folder.appending(path: "movie.mov")
        let session = try #require(AVAssetExportSession(asset: AVURLAsset(url: audio), presetName: AVAssetExportPresetPassthrough))
        try await session.export(to: movie, as: .mov)
        #expect(abs(try await AudioExporter.duration(of: movie) - 2) < 0.1)
        let samples = try read(try await AudioExporter.export(request(movie, format: .wav)))
        #expect(abs(samples.seconds - 2) < 0.1)
        #expect(abs(frequency(samples) - 440) < 5)
    }

    @Test func writesTheTitleIntoM4A() async throws {
        let result = try await AudioExporter.export(request(try makeTone(name: "title", seconds: 1), format: .aac))
        let metadata = try await AVURLAsset(url: result).load(.commonMetadata)
        let title = try #require(metadata.first { $0.commonKey == .commonKeyTitle })
        #expect(try await title.load(.stringValue) == "Rezultat")
    }

    /// The recorder writes ADTS, which has to survive the app being killed mid-write.
    @Test func recoversATruncatedRecording() async throws {
        let whole = folder.appending(path: "draft.aac")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: 44_100, channels: 1))
        let file = try AVAudioFile(forWriting: whole, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 128_000
        ])
        try file.write(from: tone(format: format, seconds: 4))
        file.close()
        let data = try Data(contentsOf: whole)
        let truncated = folder.appending(path: "truncated.aac")
        try data.prefix(data.count / 2 + 7).write(to: truncated)

        let samples = try read(try await AudioExporter.export(request(truncated, format: .aac, quality: .high)))
        #expect(abs(samples.seconds - 2) < 0.2)
        #expect(abs(frequency(samples) - 440) < 5)
    }

    // MARK: Helpers

    private typealias Samples = (values: [Float], rate: Double, seconds: Double)

    private func request(_ source: URL, format: AudioExportFormat, quality: AudioExportQuality = .standard) -> ExportRequest {
        ExportRequest(source: source, directory: folder.appending(path: "out"), title: "Rezultat", format: format, quality: quality)
    }

    private func makeTone(
        name: String, seconds: Double, silence: Double = 0, frequency: Double = 440, sampleRate: Double = 44_100, channels: Int = 1
    ) throws -> URL {
        let url = folder.appending(path: "\(name).wav")
        let format = try #require(AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: AVAudioChannelCount(channels)))
        let file = try AVAudioFile(forWriting: url, settings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels, AVLinearPCMBitDepthKey: 16
        ])
        try file.write(from: tone(format: format, seconds: seconds, silence: silence, frequency: frequency))
        file.close()
        return url
    }

    private func makeSurroundCentre() throws -> URL {
        let url = folder.appending(path: "surround.caf")
        let layout = try #require(AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_MPEG_5_1_A))
        let format = AVAudioFormat(standardFormatWithSampleRate: 44_100, channelLayout: layout)
        let file = try AVAudioFile(forWriting: url, settings: format.settings)
        let buffer = try tone(format: format, seconds: 1)
        let channels = try #require(buffer.floatChannelData)
        for channel in 0..<6 where channel != 2 {
            for frame in 0..<Int(buffer.frameLength) { channels[channel][frame] = 0 }
        }
        try file.write(from: buffer)
        file.close()
        return url
    }

    private func tone(format: AVAudioFormat, seconds: Double, silence: Double = 0, frequency: Double = 440) throws -> AVAudioPCMBuffer {
        let frames = Int(seconds * format.sampleRate)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)))
        buffer.frameLength = AVAudioFrameCount(frames)
        let channels = try #require(buffer.floatChannelData)
        for channel in 0..<Int(format.channelCount) {
            for frame in 0..<frames {
                let time = Double(frame) / format.sampleRate
                channels[channel][frame] = time < silence ? 0 : Float(0.25 * sin(2 * .pi * frequency * time))
            }
        }
        return buffer
    }

    private func read(_ url: URL) throws -> Samples {
        let file = try AVAudioFile(forReading: url)
        let buffer = try #require(AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)))
        try file.read(into: buffer)
        let channel = try #require(buffer.floatChannelData)[0]
        let values = Array(UnsafeBufferPointer(start: channel, count: Int(buffer.frameLength)))
        return (values, file.processingFormat.sampleRate, Double(values.count) / file.processingFormat.sampleRate)
    }

    /// Measures away from the edges, where encoders and effects fade.
    private func middle(_ samples: Samples) -> ArraySlice<Float> {
        samples.values[(samples.values.count / 4)..<(samples.values.count * 3 / 4)]
    }

    private func peak(_ samples: Samples) -> Float {
        middle(samples).map(abs).max() ?? 0
    }

    private func frequency(_ samples: Samples) -> Double {
        let part = middle(samples)
        let crossings = zip(part, part.dropFirst()).count { $0 < 0 && $1 >= 0 }
        return Double(crossings) * samples.rate / Double(part.count)
    }
}
