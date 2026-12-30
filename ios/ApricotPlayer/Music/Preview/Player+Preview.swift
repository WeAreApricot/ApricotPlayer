import Foundation

/// Silences the player for a preview without the side effects of a pause: nothing is saved, and
/// playback goes on at the same place.
extension Player {
    struct PreviewHold {
        let generation: Int
        let wasPlaying: Bool
        let hasTimer: Bool
    }

    func holdForPreview() -> PreviewHold {
        let hold = PreviewHold(generation: generation, wasPlaying: isPlaying, hasTimer: isTimerRunning)
        guard isPlaying else { return hold }
        isPlaying = false
        isBuffering = false
        pauseEngines()
        cancelScheduledStart()
        silenceTask?.cancel()
        subtitleReader.stop()
        // A live stream must notice a long silence. A recording must not jump back after it.
        if isLive { pausedAt = .now }
        updateNowPlaying()
        return hold
    }

    /// Continues only what the preview itself silenced.
    func endPreviewHold(_ hold: PreviewHold) {
        guard hold.wasPlaying, hold.generation == generation, !isPlaying, phase != .failed else { return }
        // The sleep timer ran out during the preview.
        if hold.hasTimer, !isTimerRunning {
            savePosition()
            return
        }
        if phase == .ready, !isLive {
            isPlaying = true
            startEngine()
        } else {
            resume()
        }
    }

    private var isTimerRunning: Bool {
        if case .until = sleepTimer { true } else { false }
    }
}
