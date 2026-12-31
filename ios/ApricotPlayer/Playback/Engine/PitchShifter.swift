import AVFoundation

/// Shifts pitch without changing the length, with Apple's time and pitch unit at its normal rate.
///
/// At this rate the unit takes exactly as many frames as it returns, so it can work in place inside a tap.
/// Its sound comes out `latency` frames later. `init` allocates everything, `render` runs on the audio thread.
final class PitchShifter {
    /// Frames by which the shifted sound is late.
    let latency: Int

    private let unit: AudioUnit
    private let channelCount: Int
    private let maximumFrames: Int
    private let output: UnsafeMutableAudioBufferListPointer
    private let storage: UnsafeMutablePointer<Float>
    private let fadeStep: Float
    private var time = AudioTimeStamp()

    /// Set only while the unit is rendering.
    fileprivate var source: SoundChannels?
    fileprivate var sourceOffset = 0
    fileprivate var sourceFrames = 0

    private var isWanted = false
    private var hasFailed = false
    /// Frames until the first new sound comes out of the emptied unit.
    private var waiting = 0
    /// While waiting, the original sound plays after a change and silence after a jump.
    private var playsOriginalWhileWaiting = false
    private var original: Float = 1
    private var shifted: Float = 0

    /// Nil when the system does not accept the format. The sound then keeps its pitch.
    init?(sampleRate: Double, channelCount: Int, maximumFrames: Int) {
        var description = AudioComponentDescription(
            componentType: kAudioUnitType_FormatConverter, componentSubType: kAudioUnitSubType_NewTimePitch,
            componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
        )
        var created: AudioUnit?
        guard channelCount > 0, maximumFrames > 0, let component = AudioComponentFindNext(nil, &description),
              AudioComponentInstanceNew(component, &created) == noErr, let unit = created else { return nil }
        self.unit = unit
        self.channelCount = channelCount
        self.maximumFrames = maximumFrames
        fadeStep = Float(1 / (0.02 * sampleRate))
        storage = .allocate(capacity: channelCount * maximumFrames)
        storage.initialize(repeating: 0, count: channelCount * maximumFrames)
        output = AudioBufferList.allocate(maximumBuffers: channelCount)
        time.mFlags = .sampleTimeValid

        var format = AudioStreamBasicDescription(
            mSampleRate: sampleRate, mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagsNativeFloatPacked | kAudioFormatFlagIsNonInterleaved,
            mBytesPerPacket: 4, mFramesPerPacket: 1, mBytesPerFrame: 4,
            mChannelsPerFrame: UInt32(channelCount), mBitsPerChannel: 32, mReserved: 0
        )
        var frames = UInt32(maximumFrames)
        var seconds = 0.0
        var secondsSize = UInt32(MemoryLayout<Double>.size)
        let formatSize = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        func isReady() -> Bool {
            AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Input, 0, &format, formatSize) == noErr
                && AudioUnitSetProperty(unit, kAudioUnitProperty_StreamFormat, kAudioUnitScope_Output, 0, &format, formatSize) == noErr
                && AudioUnitSetProperty(unit, kAudioUnitProperty_MaximumFramesPerSlice, kAudioUnitScope_Global, 0, &frames, 4) == noErr
                && AudioUnitInitialize(unit) == noErr
                && AudioUnitGetProperty(unit, kAudioUnitProperty_Latency, kAudioUnitScope_Global, 0, &seconds, &secondsSize) == noErr
        }
        let isAccepted = isReady()
        latency = Int((seconds * sampleRate).rounded(.up))
        guard isAccepted, connect() else { return nil }
    }

    deinit {
        AudioUnitUninitialize(unit)
        AudioComponentInstanceDispose(unit)
        free(output.unsafeMutablePointer)
        storage.deallocate()
    }

    private func connect() -> Bool {
        var callback = AURenderCallbackStruct(inputProc: { reference, _, _, _, frames, data in
            guard let data else { return kAudio_ParamError }
            let shifter = Unmanaged<PitchShifter>.fromOpaque(reference).takeUnretainedValue()
            shifter.supply(UnsafeMutableAudioBufferListPointer(data), frames: Int(frames))
            return noErr
        }, inputProcRefCon: Unmanaged.passUnretained(self).toOpaque())
        let size = UInt32(MemoryLayout<AURenderCallbackStruct>.size)
        return AudioUnitSetProperty(
            unit, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback, size
        ) == noErr
    }

    // MARK: Audio thread

    func setSemitones(_ semitones: Float) {
        // The last shift stays set while the sound fades back to the original.
        if semitones != 0 { AudioUnitSetParameter(unit, kNewTimePitchParam_Pitch, kAudioUnitScope_Global, 0, semitones * 100, 0) }
        guard isWanted != (semitones != 0) else { return }
        isWanted.toggle()
        if isWanted, shifted == 0 {
            // The unit stood still while it was off and still holds the sound from then.
            empty()
            waiting = latency
            playsOriginalWhileWaiting = true
        }
    }

    /// A jump must not let the sound from before it through.
    func reset() {
        empty()
        waiting = isWanted ? latency : 0
        playsOriginalWhileWaiting = false
        original = isWanted ? 0 : 1
        shifted = 0
    }

    /// The unit holds almost twice its latency of earlier sound, so waiting for the latency alone is not enough.
    /// It keeps the chosen pitch and does not allocate.
    private func empty() {
        if AudioUnitReset(unit, kAudioUnitScope_Global, 0) != noErr { hasFailed = true }
    }

    func render(_ channels: SoundChannels, frames: Int) {
        guard isWanted || shifted > 0 || original < 1, !hasFailed, channels.count == channelCount else { return }
        var start = 0
        while start < frames {
            var count = min(frames - start, maximumFrames)
            if waiting > 0 { count = min(count, waiting) }
            guard shift(channels, start: start, count: count) else {
                hasFailed = true
                return
            }
            mix(channels, start: start, count: count)
            waiting = max(waiting - count, 0)
            start += count
        }
    }

    private func shift(_ channels: SoundChannels, start: Int, count: Int) -> Bool {
        for channel in 0..<channelCount {
            output[channel] = AudioBuffer(
                mNumberChannels: 1, mDataByteSize: UInt32(count * MemoryLayout<Float>.size),
                mData: storage + channel * maximumFrames
            )
        }
        source = channels
        sourceOffset = start
        sourceFrames = count
        var flags = AudioUnitRenderActionFlags()
        let status = AudioUnitRender(unit, &flags, &time, 0, UInt32(count), output.unsafeMutablePointer)
        source = nil
        time.mSampleTime += Double(count)
        return status == noErr
    }

    fileprivate func supply(_ buffers: UnsafeMutableAudioBufferListPointer, frames: Int) {
        let available = min(frames, sourceFrames)
        for channel in 0..<buffers.count {
            guard let data = buffers[channel].mData?.assumingMemoryBound(to: Float.self) else { continue }
            for frame in 0..<frames { data[frame] = 0 }
            guard let source, channel < source.count else { continue }
            for frame in 0..<available {
                // One damaged sample would otherwise spread over a whole analysis window.
                let sample = source[channel, sourceOffset + frame]
                if sample.isFinite { data[frame] = sample }
            }
        }
        sourceOffset += available
        sourceFrames -= available
    }

    private func mix(_ channels: SoundChannels, start: Int, count: Int) {
        let originalTarget: Float = waiting > 0 ? (playsOriginalWhileWaiting ? 1 : 0) : (isWanted ? 0 : 1)
        let shiftedTarget: Float = waiting == 0 && isWanted ? 1 : 0
        var originalLevel = original
        var shiftedLevel = shifted
        for channel in 0..<channelCount {
            let samples = storage + channel * maximumFrames
            originalLevel = original
            shiftedLevel = shifted
            for frame in 0..<count {
                originalLevel = approach(originalTarget, from: originalLevel)
                shiftedLevel = approach(shiftedTarget, from: shiftedLevel)
                channels[channel, start + frame] = channels[channel, start + frame] * originalLevel + samples[frame] * shiftedLevel
            }
        }
        original = originalLevel
        shifted = shiftedLevel
    }

    private func approach(_ target: Float, from level: Float) -> Float {
        level < target ? min(level + fadeStep, target) : max(level - fadeStep, target)
    }
}
