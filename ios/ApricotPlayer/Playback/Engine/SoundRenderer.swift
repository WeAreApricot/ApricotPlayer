import AVFoundation

/// Filters the sound of one audio track. Each tap owns one renderer, and each channel has its own filter memory.
///
/// `prepare` allocates everything. `render` runs on the audio thread and must not allocate, lock or wait.
/// The system never calls the two at the same time.
final class SoundRenderer {
    /// Coefficients change once in this many frames while a setting is moving. Larger steps click on low tones.
    private static let glideFrames = 16
    private static let ceiling: Float = 0.99

    let processor: AudioProcessor
    private let parameters: SoundParameters
    private let bandCount = SoundParameters.bandCount

    private let frequencies: UnsafeMutablePointer<Double>
    private let current: UnsafeMutablePointer<EqualizerFilter>
    private let target: UnsafeMutablePointer<EqualizerFilter>
    /// Indices of the bands that change the sound.
    private let active: UnsafeMutablePointer<Int>
    private var activeCount = 0

    /// Two values for each band of each channel.
    private var memory: UnsafeMutablePointer<SIMD2<Double>>?
    /// Current peak reduction of each channel.
    private var reduction: UnsafeMutablePointer<Float>?
    private var channelCount = 0
    private var sampleRate = 0.0

    private var revision = -1
    private var level = 1.0
    private var targetLevel = 1.0
    private var isBoosting = false
    private var glideBlocks = 0
    private var glideLength = 0
    private var glidePart = 1.0
    private var release: Float = 0

    init(processor: AudioProcessor) {
        self.processor = processor
        parameters = processor.parameters
        frequencies = .allocate(capacity: bandCount)
        current = .allocate(capacity: bandCount)
        target = .allocate(capacity: bandCount)
        active = .allocate(capacity: bandCount)
        for index in 0..<bandCount { (frequencies + index).initialize(to: AudioEffects.frequencies[index]) }
        current.initialize(repeating: .flat, count: bandCount)
        target.initialize(repeating: .flat, count: bandCount)
        active.initialize(repeating: 0, count: bandCount)
    }

    deinit {
        frequencies.deallocate()
        current.deallocate()
        target.deallocate()
        active.deallocate()
        memory?.deallocate()
        reduction?.deallocate()
    }

    /// Accepts 32-bit floating-point sound. Anything else passes through unchanged.
    func prepare(_ format: AudioStreamBasicDescription) {
        memory?.deallocate()
        reduction?.deallocate()
        memory = nil
        reduction = nil
        channelCount = 0

        let flags = format.mFormatFlags
        guard format.mFormatID == kAudioFormatLinearPCM, flags & kAudioFormatFlagIsFloat != 0,
              flags & kAudioFormatFlagIsBigEndian == 0, format.mBitsPerChannel == 32,
              format.mSampleRate > 0, format.mChannelsPerFrame > 0 else { return }
        channelCount = Int(format.mChannelsPerFrame)
        sampleRate = format.mSampleRate
        let newMemory = UnsafeMutablePointer<SIMD2<Double>>.allocate(capacity: channelCount * bandCount)
        newMemory.initialize(repeating: .zero, count: channelCount * bandCount)
        memory = newMemory
        let newReduction = UnsafeMutablePointer<Float>.allocate(capacity: channelCount)
        newReduction.initialize(repeating: 1, count: channelCount)
        reduction = newReduction

        // A setting settles in 0.3 seconds, which avoids clicks. The limiter recovers in about 0.1 seconds.
        glideLength = Int(0.3 * sampleRate / Double(Self.glideFrames)) + 1
        glidePart = 1 - exp(-Double(Self.glideFrames) / (0.03 * sampleRate))
        release = Float(1 - exp(-1 / (0.1 * sampleRate)))
        reset()
    }

    /// Forgets the earlier sound, for example after a jump, and applies the settings at once.
    func reset() {
        guard let memory, let reduction else { return }
        for index in 0..<(channelCount * bandCount) { memory[index] = .zero }
        for channel in 0..<channelCount { reduction[channel] = 1 }
        loadTargets()
        settle()
    }

    func render(_ buffers: UnsafeMutableAudioBufferListPointer, frames requested: Int) {
        guard let memory, let reduction else { return }
        // The list must match the prepared format, otherwise the sound stays untouched.
        var frames = requested
        var channels = 0
        for index in 0..<buffers.count {
            let buffer = buffers[index]
            let stride = Int(buffer.mNumberChannels)
            guard buffer.mData != nil, stride > 0 else { return }
            channels += stride
            frames = min(frames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * stride))
        }
        guard frames > 0, channels <= channelCount else { return }

        processor.measure(peak: peak(of: buffers, frames: frames), frames: frames)
        if parameters.revision != revision {
            loadTargets()
            glideBlocks = glideLength
        }
        guard glideBlocks > 0 || activeCount > 0 || level != 1 else { return }

        var start = 0
        while start < frames {
            let count = glideBlocks > 0 ? min(Self.glideFrames, frames - start) : frames - start
            let startLevel = level
            if glideBlocks > 0 { glide() }
            let levelStep = (level - startLevel) / Double(count)
            var channel = 0
            for index in 0..<buffers.count {
                let stride = Int(buffers[index].mNumberChannels)
                guard let data = buffers[index].mData else { return }
                let samples = data.assumingMemoryBound(to: Float.self)
                for offset in 0..<stride {
                    filter(
                        samples + start * stride + offset, stride: stride, count: count,
                        memory: memory + channel * bandCount, reduction: reduction + channel,
                        level: startLevel, levelStep: levelStep
                    )
                    channel += 1
                }
            }
            start += count
            if glideBlocks > 0 {
                glideBlocks -= 1
                if glideBlocks == 0 { settle() }
            }
        }
    }

    private func peak(of buffers: UnsafeMutableAudioBufferListPointer, frames: Int) -> Float {
        var peak: Float = 0
        for index in 0..<buffers.count {
            guard let data = buffers[index].mData else { continue }
            let samples = data.assumingMemoryBound(to: Float.self)
            for sample in 0..<(frames * Int(buffers[index].mNumberChannels)) {
                peak = max(peak, abs(samples[sample]))
            }
        }
        return peak
    }

    private func filter(
        _ samples: UnsafeMutablePointer<Float>, stride: Int, count: Int,
        memory: UnsafeMutablePointer<SIMD2<Double>>, reduction: UnsafeMutablePointer<Float>,
        level: Double, levelStep: Double
    ) {
        var level = level
        var held = reduction.pointee
        for frame in 0..<count {
            let input = samples[frame * stride]
            // One damaged sample must not stay in the filter memory.
            var value = input.isFinite ? Double(input) : 0
            for position in 0..<activeCount {
                let band = active[position]
                let filter = current[band]
                let state = memory[band]
                let output = filter.b0 * value + state.x
                memory[band] = SIMD2(
                    filter.b1 * value - filter.a1 * output + state.y,
                    filter.b2 * value - filter.a2 * output
                )
                value = output
            }
            level += levelStep
            var output = Float(value * level)
            if isBoosting {
                output = AudioProcessor.limit(output)
            } else {
                // Lowers a peak at once and recovers slowly, so sound below full scale keeps its shape.
                held += (1 - held) * release
                let size = abs(output)
                if size * held > Self.ceiling { held = Self.ceiling / size }
                output *= held
            }
            samples[frame * stride] = min(max(output, -1), 1)
        }
        reduction.pointee = held
    }

    private func loadTargets() {
        // Read first: a change that arrives meanwhile is then loaded on the next call.
        revision = parameters.revision
        for index in 0..<bandCount {
            target[index] = EqualizerFilter(
                frequency: frequencies[index], gain: Double(parameters.gain(ofBand: index)), sampleRate: sampleRate
            )
        }
        let boost = parameters.boost
        isBoosting = boost > 1
        targetLevel = Double(parameters.level) * Double(boost)
        activeCount = 0
        for index in 0..<bandCount where !current[index].isFlat || !target[index].isFlat {
            active[activeCount] = index
            activeCount += 1
        }
    }

    private func glide() {
        for position in 0..<activeCount {
            let band = active[position]
            current[band].approach(target[band], by: glidePart)
        }
        level += (targetLevel - level) * glidePart
    }

    /// Finishes a change and drops the bands that no longer affect the sound.
    private func settle() {
        glideBlocks = 0
        level = targetLevel
        activeCount = 0
        for index in 0..<bandCount {
            current[index] = target[index]
            if target[index].isFlat {
                if let memory {
                    for channel in 0..<channelCount { memory[channel * bandCount + index] = .zero }
                }
            } else {
                active[activeCount] = index
                activeCount += 1
            }
        }
    }
}
