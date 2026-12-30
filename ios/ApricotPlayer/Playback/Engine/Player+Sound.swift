import AVFoundation

/// The equalizer and ReplayGain. Both work only on local files, where the system hands over the decoded sound.
extension Player {
    func soundChanged() {
        installProcessorIfNeeded()
        applySound()
        if sound.value.replayGain != .off, sound.tags == nil {
            Task { await loadReplayGain() }
        }
    }

    /// Clears what was known about an earlier item.
    func refreshSoundStatus() {
        guard phase == .ready, sound.generation != generation else { return }
        sound.generation = generation
        sound.tags = nil
        sound.status = isLocalFile ? .ready : .unavailable
    }

    /// Streams always get neutral values, even when speech processing already uses the processor.
    func applySound() {
        guard let processor else { return }
        let isKnown = isLocalFile && sound.generation == generation
        processor.setSound(
            gains: isKnown ? sound.value.activeGains : PlaybackSound.flatGains,
            replayGain: isKnown ? sound.replayGain ?? 0 : 0
        )
    }

    func loadReplayGain() async {
        guard isLocalFile, phase == .ready, sound.value.replayGain != .off, sound.tags == nil,
              let asset = engine.currentItem?.asset else { return }
        let generation = generation
        let tags = await ReplayGainReader.tags(in: asset)
        guard generation == self.generation, sound.generation == generation else { return }
        sound.tags = tags
        applySound()
    }
}
