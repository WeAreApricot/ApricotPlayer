/// Mono and stereo balance. Only arithmetic, for the audio thread.
struct OutputMix: Equatable {
    /// 0 keeps the channels, 1 plays their average in all of them.
    private var mono: Float = 0
    private var left: Float = 1
    private var right: Float = 1

    init() {}

    /// The side that is moved away from gets quieter, the other one stays as it was.
    init(balance: Float, isMono: Bool) {
        mono = isMono ? 1 : 0
        left = 1 - max(balance, 0)
        right = 1 + min(balance, 0)
    }

    var isNeutral: Bool { mono == 0 && left == 1 && right == 1 }

    mutating func approach(_ target: OutputMix, by part: Float) {
        mono += (target.mono - mono) * part
        left += (target.left - left) * part
        right += (target.right - right) * part
    }

    static func apply(from old: OutputMix, to new: OutputMix, on channels: SoundChannels, start: Int, count: Int) {
        guard channels.count > 1 else { return }
        let share = 1 / Float(channels.count)
        for frame in 0..<count {
            let part = Float(frame + 1) / Float(count)
            let mono = old.mono + (new.mono - old.mono) * part
            if mono > 0 {
                var average: Float = 0
                for channel in 0..<channels.count { average += channels[channel, start + frame] * share }
                for channel in 0..<channels.count {
                    let sample = channels[channel, start + frame]
                    channels[channel, start + frame] = sample + (average - sample) * mono
                }
            }
            // Surround sound has no single left and right.
            guard channels.count == 2 else { continue }
            channels[0, start + frame] *= old.left + (new.left - old.left) * part
            channels[1, start + frame] *= old.right + (new.right - old.right) * part
        }
    }
}
