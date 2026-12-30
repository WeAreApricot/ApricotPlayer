import AVFoundation

/// Everything that changes loudness meets here: the listener's volume, the sleep timer and the fades.
extension Player {
    private static var pauseFadeSeconds: Double { 0.3 }

    func applyVolume() {
        let common = PlaybackVolume.gain(percent: preferences.volume) * sleepGain * pauseGain
        engine.volume = common * incomingGain
        outgoing?.engine.volume = common * (outgoing?.gain ?? 0)
        standby?.engine.volume = common
    }

    func setVolume(_ percent: Int) {
        preferences.volume = min(max(percent, 0), 100)
    }

    func changeVolume(by percent: Int) {
        setVolume(preferences.volume + percent)
        announce(String(localized: "Glasnost \(PlaybackVolume.text(preferences.volume))"), short: PlaybackVolume.text(preferences.volume))
    }

    // MARK: Fades at a pause

    /// The listener's own pause. System interruptions use `pause`, which is immediate.
    func pauseSoftly() {
        guard fadesNow else {
            pause()
            return
        }
        resumesAfterInterruption = false
        retryTask?.cancel()
        isPlaying = false
        isBuffering = false
        didPause()
        fade(to: 0) { player in
            player.pauseEngines()
            player.savePosition()
        }
    }

    func stopSoftly() {
        guard fadesNow else {
            stop()
            return
        }
        pauseSoftly()
        // The same fade, followed by closing the media.
        fade(to: 0) { $0.stop() }
    }

    private var fadesNow: Bool { preferences.fadesPause && isPlaying && phase == .ready && engine.rate != 0 }

    func fadeIn() {
        guard preferences.fadesPause else {
            endPauseFade()
            return
        }
        // A pause that has not finished yet rises again from where it is.
        if pauseFade == nil { pauseGain = 0 }
        fade(to: 1) { _ in }
    }

    func endPauseFade() {
        pauseFade?.cancel()
        pauseFade = nil
        pauseGain = 1
        applyVolume()
    }

    private func fade(to target: Float, then finish: @escaping @MainActor (Player) -> Void) {
        pauseFade?.cancel()
        let origin = pauseGain
        applyVolume()
        pauseFade = Task {
            let clock = ContinuousClock()
            let start = clock.now
            var progress = 0.0
            while progress < 1 {
                do { try await Task.sleep(for: .milliseconds(15)) } catch { return }
                progress = min((clock.now - start) / .seconds(Self.pauseFadeSeconds), 1)
                pauseGain = origin + (target - origin) * Float(progress)
                applyVolume()
            }
            pauseFade = nil
            finish(self)
            pauseGain = 1
            applyVolume()
        }
    }

    func pauseEngines() {
        engine.pause()
        outgoing?.engine.pause()
    }
}
