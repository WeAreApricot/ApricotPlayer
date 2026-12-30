import AVFoundation

/// Renders a copy of a local audio file faster than real time. The source is only ever read.
enum AudioExporter {
    @concurrent
    static func export(
        _ request: ExportRequest,
        progress: @escaping @Sendable (Double) -> Void = { _ in }
    ) async throws -> URL {
        let scope = request.scope ?? request.source
        let hasAccess = scope.startAccessingSecurityScopedResource()
        defer { if hasAccess { scope.stopAccessingSecurityScopedResource() } }

        let workspace = URL.temporaryDirectory.appending(path: "ApricotExport-\(UUID().uuidString)", directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: workspace, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: workspace) }

        var result = workspace.appending(path: "audio.\(request.format.fileExtension)")
        let input = try await readableAudio(request.source, workspace: workspace)
        try render(request, from: input, to: result, progress: progress)

        if request.format.fileExtension == "m4a" {
            let tagged = workspace.appending(path: "tagged.m4a")
            do {
                try await copyMetadata(for: request, audio: result, to: tagged)
                result = tagged
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                // The audio itself is complete. A source with unusual tags should not lose the export.
            }
        }
        try Task.checkCancellation()
        return try ToolStorage.moveIntoPlace(result, directory: request.directory, title: request.title)
    }

    @concurrent
    static func duration(of url: URL) async throws -> Double {
        let hasAccess = url.startAccessingSecurityScopedResource()
        defer { if hasAccess { url.stopAccessingSecurityScopedResource() } }
        if let file = try? AVAudioFile(forReading: url) {
            return Double(file.length) / file.processingFormat.sampleRate
        }
        let asset = AVURLAsset(url: url)
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first,
              let range = try? await track.load(.timeRange), range.duration.seconds > 0
        else { throw AudioToolError.unreadable }
        return range.duration.seconds
    }

    /// Opens audio directly. Some video containers first need their sound track extracted.
    private static func readableAudio(_ url: URL, workspace: URL) async throws -> AVAudioFile {
        if let file = try? AVAudioFile(forReading: url) { return file }
        let extracted = workspace.appending(path: "extracted.m4a")
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: url), presetName: AVAssetExportPresetAppleM4A) else {
            throw AudioToolError.unreadable
        }
        do {
            try await session.export(to: extracted, as: .m4a)
            return try AVAudioFile(forReading: extracted)
        } catch {
            try Task.checkCancellation()
            throw AudioToolError.unreadable
        }
    }

    private static func render(_ request: ExportRequest, from input: AVAudioFile, to output: URL, progress: (Double) -> Void) throws {
        let sourceFormat = input.processingFormat
        guard input.length > 0 else { throw AudioToolError.empty }

        let start = AVAudioFramePosition((request.start * sourceFormat.sampleRate).rounded())
        let end = request.end.map { AVAudioFramePosition(($0 * sourceFormat.sampleRate).rounded()) } ?? input.length
        // A displayed duration can be rounded slightly past the last frame.
        let lastFrame = min(end, input.length)
        guard start >= 0, lastFrame > start, lastFrame - start <= AVAudioFramePosition(UInt32.max) else {
            throw AudioToolError.invalidRange
        }

        let sampleRate = request.format.sampleRate(forSource: sourceFormat.sampleRate)
        let channels = min(sourceFormat.channelCount, 2)
        guard let format = AVAudioFormat(standardFormatWithSampleRate: sampleRate, channels: channels),
              let renderFormat = AVAudioFormat(standardFormatWithSampleRate: sourceFormat.sampleRate, channels: channels)
        else { throw AudioToolError.renderFailed }
        let sourceBits = input.fileFormat.streamDescription.pointee.mBitsPerChannel
        let bitDepth = sourceBits > 16 ? 24 : 16
        let seconds = Double(lastFrame - start) / sourceFormat.sampleRate / request.effects.tempo
        try checkSpace(for: request, seconds: seconds, sampleRate: sampleRate, channels: Int(channels), bitDepth: bitDepth, at: output)

        let engine = AVAudioEngine()
        try engine.enableManualRenderingMode(.offline, format: renderFormat, maximumFrameCount: 4_096)
        let player = AVAudioPlayerNode()
        engine.attach(player)
        var chain: [AVAudioNode] = [player]
        var latency = 0.0

        if request.effects.changesEqualizer {
            let equalizer = makeEqualizer(request.effects, sampleRate: sourceFormat.sampleRate)
            engine.attach(equalizer)
            chain.append(equalizer)
        }
        let timePitch = request.effects.changesTiming ? AVAudioUnitTimePitch() : nil
        if let timePitch {
            timePitch.rate = Float(request.effects.tempo)
            timePitch.pitch = Float(request.effects.semitones * 100)
            engine.attach(timePitch)
            chain.append(timePitch)
        }
        // The mixer folds surround into stereo. Mono and stereo skip it, because it lowers mono by 3 dB.
        chain.append(sourceFormat.channelCount > 2 ? engine.mainMixerNode : engine.outputNode)
        for (node, next) in zip(chain, chain.dropFirst()) {
            engine.connect(node, to: next, format: sourceFormat)
        }

        player.scheduleSegment(input, startingFrame: start, frameCount: AVAudioFrameCount(lastFrame - start), at: nil)
        try engine.start()
        defer { engine.stop() }
        player.play()
        if let timePitch { latency = timePitch.auAudioUnit.latency }

        let file = try AVAudioFile(
            forWriting: output,
            settings: request.format.settings(sampleRate: sampleRate, channels: Int(channels), bitDepth: bitDepth, quality: request.quality),
            commonFormat: format.commonFormat,
            interleaved: format.isInterleaved
        )
        let resampler = try sampleRate == sourceFormat.sampleRate ? nil : AudioResampler(from: renderFormat, to: format)
        try pump(engine, into: file, resampler: resampler,
                 skipping: AVAudioFramePosition(latency * sourceFormat.sampleRate),
                 frames: AVAudioFramePosition((seconds * sourceFormat.sampleRate).rounded()), progress: progress)
        file.close()
    }

    /// Pulls audio through the engine, dropping the silence an effect adds at the start.
    private static func pump(
        _ engine: AVAudioEngine,
        into file: AVAudioFile,
        resampler: AudioResampler?,
        skipping: AVAudioFramePosition,
        frames: AVAudioFramePosition,
        progress: (Double) -> Void
    ) throws {
        guard let buffer = AVAudioPCMBuffer(pcmFormat: engine.manualRenderingFormat, frameCapacity: engine.manualRenderingMaximumFrameCount) else {
            throw AudioToolError.renderFailed
        }
        var toSkip = skipping
        var written: AVAudioFramePosition = 0
        var reported = 0.0
        var stalls = 0
        while written < frames {
            try Task.checkCancellation()
            let wanted = toSkip > 0 ? toSkip : frames - written
            let count = AVAudioFrameCount(min(wanted, AVAudioFramePosition(buffer.frameCapacity)))
            switch try engine.renderOffline(count, to: buffer) {
            case .success where buffer.frameLength > 0:
                stalls = 0
                if toSkip > 0 {
                    toSkip -= AVAudioFramePosition(buffer.frameLength)
                } else {
                    if let resampler {
                        try resampler.convert(buffer) { try file.write(from: $0) }
                    } else {
                        try file.write(from: buffer)
                    }
                    written += AVAudioFramePosition(buffer.frameLength)
                }
            case .success, .cannotDoInCurrentContext, .insufficientDataFromInputNode:
                stalls += 1
                guard stalls < 1_000 else { throw AudioToolError.renderFailed }
            case .error:
                throw AudioToolError.renderFailed
            @unknown default:
                throw AudioToolError.renderFailed
            }
            let fraction = Double(written) / Double(frames)
            if fraction - reported >= 0.01 {
                reported = fraction
                progress(fraction)
            }
        }
        try resampler?.convert(nil) { try file.write(from: $0) }
    }

    private static func makeEqualizer(_ effects: AudioEffects, sampleRate: Double) -> AVAudioUnitEQ {
        let equalizer = AVAudioUnitEQ(numberOfBands: AudioEffects.frequencies.count)
        equalizer.globalGain = Float(effects.preamp)
        for (index, band) in equalizer.bands.enumerated() {
            let frequency = AudioEffects.frequencies[index]
            band.filterType = .parametric
            band.frequency = Float(min(frequency, sampleRate * 0.45))
            band.bandwidth = 0.67
            band.gain = Float(effects.gains[index])
            band.bypass = effects.gains[index] == 0 || frequency >= sampleRate / 2
        }
        return equalizer
    }

    private static func checkSpace(
        for request: ExportRequest,
        seconds: Double,
        sampleRate: Double,
        channels: Int,
        bitDepth: Int,
        at output: URL
    ) throws {
        let bytes = request.format.estimatedByteCount(
            seconds: seconds, sampleRate: sampleRate, channels: channels, bitDepth: bitDepth, quality: request.quality
        )
        if let limit = request.format.maximumByteCount, bytes > limit { throw AudioToolError.tooLarge }
        // Tagging an M4A briefly needs a second copy.
        let needed = request.format.fileExtension == "m4a" ? bytes * 2 : bytes
        let values = try? output.deletingLastPathComponent().resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        if let available = values?.volumeAvailableCapacityForImportantUsage, available > 0, Double(available) < needed + 50_000_000 {
            throw AudioToolError.notEnoughSpace
        }
    }

    private static func copyMetadata(for request: ExportRequest, audio: URL, to output: URL) async throws {
        let title = AVMutableMetadataItem()
        title.identifier = .commonIdentifierTitle
        title.value = request.title as NSString
        title.extendedLanguageTag = "und"
        let original = (try? await AVURLAsset(url: request.source).load(.commonMetadata)) ?? []
        guard let session = AVAssetExportSession(asset: AVURLAsset(url: audio), presetName: AVAssetExportPresetPassthrough) else {
            throw AudioToolError.renderFailed
        }
        session.metadata = original.filter { $0.commonKey != .commonKeyTitle } + [title]
        try await session.export(to: output, as: .m4a)
    }
}
