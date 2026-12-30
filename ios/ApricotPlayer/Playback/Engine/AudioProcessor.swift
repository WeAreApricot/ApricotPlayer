import AVFoundation
import MediaToolbox
import Synchronization

/// Raises quiet speech, shifts pitch, applies the equalizer, ReplayGain and output choices, and detects silence. All state crossing to the audio thread is lock-free.
final class AudioProcessor: Sendable {
    let parameters: SoundParameters
    private let quietFrames = Atomic<Int>(0)
    private let sampleRate = Atomic<Int>(44_100)

    init(gain: Float) {
        parameters = SoundParameters(boost: gain)
    }

    var gain: Float {
        get { parameters.boost }
        set { parameters.boost = newValue }
    }

    /// Lowers the whole sound by the equalizer's largest boost, so boosted bands keep their headroom.
    func setSound(gains: [Double], replayGain: Double) {
        let decibels = replayGain - EqualizerFilter.peakBoost(of: gains)
        parameters.set(gains: gains, level: pow(10, decibels / 20))
    }

    /// Choices that also work on streams.
    func setOutput(_ sound: PlaybackSound) {
        parameters.setOutput(
            balance: Float(sound.balance) / 100, isMono: sound.isMono, isLeveling: sound.evensVolume,
            semitones: Float(sound.pitch)
        )
    }

    /// True after about 0.4 seconds without audible sound.
    var isSilent: Bool {
        quietFrames.load(ordering: .relaxed) > sampleRate.load(ordering: .relaxed) * 2 / 5
    }

    func makeMix(for tracks: [AVAssetTrack]) -> AVAudioMix {
        let mix = AVMutableAudioMix()
        mix.inputParameters = tracks.compactMap { track in
            guard let tap = makeTap() else { return nil }
            let parameters = AVMutableAudioMixInputParameters(track: track)
            parameters.audioTapProcessor = tap
            return parameters
        }
        return mix
    }

    /// Every tap gets its own renderer, so tracks never share filter memory.
    private func makeTap() -> MTAudioProcessingTap? {
        let info = Unmanaged.passRetained(SoundRenderer(processor: self))
        var callbacks = MTAudioProcessingTapCallbacks(
            version: kMTAudioProcessingTapCallbacksVersion_0,
            clientInfo: info.toOpaque(),
            init: { _, clientInfo, storage in storage.pointee = clientInfo },
            finalize: { tap in
                Unmanaged<SoundRenderer>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).release()
            },
            prepare: { tap, maximumFrames, format in
                let renderer = AudioProcessor.renderer(of: tap)
                renderer.processor.prepare(format.pointee)
                renderer.prepare(format.pointee, maximumFrames: maximumFrames)
            },
            unprepare: nil,
            process: { tap, frames, _, buffers, framesOut, flagsOut in
                let status = MTAudioProcessingTapGetSourceAudio(tap, frames, buffers, flagsOut, nil, framesOut)
                guard status == noErr else { return }
                let renderer = AudioProcessor.renderer(of: tap)
                if flagsOut.pointee & kMTAudioProcessingTapFlag_StartOfStream != 0 { renderer.reset() }
                renderer.render(UnsafeMutableAudioBufferListPointer(buffers), frames: framesOut.pointee)
            }
        )
        var tap: MTAudioProcessingTap?
        let status = MTAudioProcessingTapCreate(
            kCFAllocatorDefault, &callbacks, kMTAudioProcessingTapCreationFlag_PostEffects, &tap
        )
        if status != noErr || tap == nil { info.release() }
        return tap
    }

    private static func renderer(of tap: MTAudioProcessingTap) -> SoundRenderer {
        Unmanaged<SoundRenderer>.fromOpaque(MTAudioProcessingTapGetStorage(tap)).takeUnretainedValue()
    }

    private func prepare(_ format: AudioStreamBasicDescription) {
        sampleRate.store(Int(format.mSampleRate), ordering: .relaxed)
        quietFrames.store(0, ordering: .relaxed)
    }

    /// Follows the original sound, before any processing.
    func measure(peak: Float, frames: Int) {
        // About -42 dB, below ordinary speech and above usual background noise.
        if peak < 0.008 {
            quietFrames.wrappingAdd(frames, ordering: .relaxed)
        } else {
            quietFrames.store(0, ordering: .relaxed)
        }
    }

    /// Leaves normal levels unchanged and rounds the peaks, so the output never exceeds full scale.
    static func limit(_ sample: Float) -> Float {
        let knee: Float = 0.8
        let level = abs(sample)
        guard level > knee else { return sample }
        let limited = knee + (1 - knee) * tanh((level - knee) / (1 - knee))
        return sample < 0 ? -limited : limited
    }
}
