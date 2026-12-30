import AVFoundation
import UIKit

extension Player {
    // MARK: Audio session

    /// Activates audio only when the listener starts playback.
    func activateSession() -> Bool {
        let session = AVAudioSession.sharedInstance()
        do {
            switch current?.kind {
            case .iptv:
                try session.setCategory(.playback, mode: .moviePlayback)
            case .radio:
                try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
            default:
                // Spoken audio pauses for navigation prompts instead of playing under them.
                try session.setCategory(.playback, mode: .spokenAudio, policy: .longFormAudio)
            }
            try session.setActive(true)
        } catch {
            let text = String(localized: "Zvoka zdaj ni mogoče predvajati. Morda ga uporablja klic ali druga aplikacija.")
            errorText = text
            library.message = text
            return false
        }
        errorText = nil
        connectRemote()
        return true
    }

    func deactivateSession() {
        // Failure only means that another player is not told it may resume.
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func observeSystem() {
        let center = NotificationCenter.default
        _ = center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            let options = note.userInfo?[AVAudioSessionInterruptionOptionKey] as? UInt ?? 0
            MainActor.assumeIsolated { self?.interruptionChanged(type: type, options: options) }
        }
        _ = center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            MainActor.assumeIsolated { self?.routeChanged(reason: reason) }
        }
        _ = center.addObserver(forName: AVAudioSession.mediaServicesWereResetNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.mediaServicesReset() }
        }
        _ = center.addObserver(forName: UIApplication.didEnterBackgroundNotification, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.savePosition() }
        }
        _ = center.addObserver(forName: AVPlayerItem.didPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.object as? AVPlayerItem).map(ObjectIdentifier.init)
            MainActor.assumeIsolated {
                guard let self, self.isCurrentItem(id) else { return }
                self.itemEnded(self.generation)
            }
        }
        _ = center.addObserver(forName: AVPlayerItem.failedToPlayToEndTimeNotification, object: nil, queue: .main) { [weak self] note in
            let id = (note.object as? AVPlayerItem).map(ObjectIdentifier.init)
            let error = note.userInfo?[AVPlayerItemFailedToPlayToEndTimeErrorKey] as? any Error
            MainActor.assumeIsolated {
                guard let self, self.isCurrentItem(id) else { return }
                self.fail(error)
            }
        }
    }

    private func isCurrentItem(_ id: ObjectIdentifier?) -> Bool {
        guard let id, let item = engine.currentItem else { return false }
        return ObjectIdentifier(item) == id
    }

    func interruptionChanged(type: UInt?, options: UInt) {
        switch type.flatMap(AVAudioSession.InterruptionType.init) {
        case .began:
            // The system may pause the engine just before this notification.
            let justPaused = externallyPausedAt.map { Date.now.timeIntervalSince($0) < 1 } ?? false
            let resumes = isPlaying || justPaused
            pause()
            externallyPausedAt = nil
            resumesAfterInterruption = resumes
        case .ended:
            let shouldResume = AVAudioSession.InterruptionOptions(rawValue: options).contains(.shouldResume)
            if resumesAfterInterruption, shouldResume { resume() }
            resumesAfterInterruption = false
        default:
            break
        }
    }

    func routeChanged(reason: UInt?) {
        // Unplugged headphones must never move playback to the loudspeaker.
        if reason.flatMap(AVAudioSession.RouteChangeReason.init) == .oldDeviceUnavailable { pause() }
    }

    func mediaServicesReset() {
        let position = elapsed
        let muted = engine.isMuted
        savePosition()
        closeItem()
        engineObservations.removeAll()
        if let timeObserver { engine.removeTimeObserver(timeObserver) }
        outputs = PlaybackOutputs()
        subtitleReader = SubtitleReader()
        engine = AVPlayer()
        engine.isMuted = muted
        engine.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        observeEngine()
        resumesAfterInterruption = false
        isPlaying = false
        prepareIdle()
        if !isLive { elapsed = position }
        updateNowPlaying()
    }

    // MARK: Lock screen and headphones

    private func connectRemote() {
        remote.connect { [weak self] command in self?.perform(command) }
    }

    private func perform(_ command: RemoteCommand) {
        switch command {
        case .play: resume()
        case .pause: pause()
        case .toggle: toggle()
        case .stop: pause()
        case .next: next()
        case .previous: previous()
        case .skipForward: skipForward()
        case .skipBack: skipBack()
        case .seek(let seconds): seek(to: seconds)
        case .rate(let rate): setRate(rate)
        }
    }

    func updateNowPlaying() {
        guard let current else {
            nowPlaying.clear()
            remote.disable()
            return
        }
        // Nothing is published before the listener starts playback for the first time.
        guard remote.isConnected else { return }
        nowPlaying.update(
            track: current,
            detail: streamTitle,
            elapsed: elapsed,
            duration: isLive ? nil : duration,
            rate: effectiveRate,
            isRunning: isPlaying && phase == .ready,
            isLive: isLive,
            isVideo: isVideo
        )
        remote.update(
            canSeek: canSeek,
            canGoNext: canGoNext,
            canGoPrevious: canGoPrevious,
            prefersSkips: preferences.lockScreenSkips,
            skipBack: preferences.skipBack,
            skipForward: preferences.skipForward
        )
    }
}
