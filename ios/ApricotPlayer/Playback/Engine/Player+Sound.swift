import AVFoundation

/// The equalizer and ReplayGain work only on local files. Pitch, balance, mono and even volume also work on streams
/// for which the system hands over the decoded sound.
extension Player {
    func needsProcessor(isLocal: Bool) -> Bool {
        preferences.voiceBoost > 0 || sound.value.needsOutputProcessing || (isLocal && sound.value.needsProcessing)
    }

    func soundChanged() {
        // It was prepared with the previous choice and is prepared again when it is needed.
        discardStandby()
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
        sound.canProcess = nil
        sound.isStereo = false
        sound.status = isLocalFile ? .ready : .unavailable
    }

    /// Streams always get neutral values, even when speech processing already uses the processor.
    func applySound() {
        guard let processor else { return }
        let isKnown = isLocalFile && sound.generation == generation
        apply(sound.value, tags: sound.tags, isLocal: isKnown, to: processor)
    }

    func apply(_ value: PlaybackSound, tags: ReplayGain?, isLocal: Bool, to processor: AudioProcessor) {
        processor.setSound(
            gains: isLocal ? value.activeGains : PlaybackSound.flatGains,
            replayGain: isLocal ? tags?.decibels(for: value.replayGain) ?? 0 : 0
        )
        processor.setOutput(value)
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
