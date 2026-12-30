import AVFoundation

extension Player {
    func observeEngine() {
        engineObservations = [
            engine.observe(\.rate) { [weak self] _, _ in
                Task { @MainActor in self?.engineRateChanged() }
            },
            engine.observe(\.timeControlStatus) { [weak self] _, _ in
                Task { @MainActor in self?.bufferingChanged() }
            }
        ]
        timeObserver = engine.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self] time in
            MainActor.assumeIsolated { self?.tick(time.seconds) }
        }
        outputs.onStreamTitle = { [weak self] title in
            guard let self, streamTitle != title else { return }
            streamTitle = title
            updateNowPlaying()
        }
        outputs.onSubtitle = { [weak self] text in
            guard let self, isPlaying, preferences.readsSubtitles else { return }
            subtitleReader.read(text)
        }
    }

    func observe(_ item: AVPlayerItem) {
        let generation = generation
        itemObservations = [
            item.observe(\.status, options: .initial) { [weak self] _, _ in
                Task { @MainActor in self?.itemStatusChanged(generation) }
            },
            item.observe(\.duration) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, generation == self.generation else { return }
                    self.updateDuration()
                }
            },
            item.observe(\.presentationSize) { [weak self] _, _ in
                Task { @MainActor in
                    guard let self, generation == self.generation else { return }
                    let size = self.engine.currentItem?.presentationSize ?? .zero
                    self.isVideo = size.width > 0 && size.height > 0
                }
            }
        ]
    }

    private func bufferingChanged() {
        isBuffering = phase == .ready && engine.timeControlStatus == .waitingToPlayAtSpecifiedRate
    }

    /// Follows changes made outside this class, such as the video controls or a system pause.
    private func engineRateChanged() {
        guard phase == .ready else { return }
        if engine.rate == 0, isPlaying {
            // Reaching the end also sets the rate to zero. That event is handled separately.
            if let duration, engine.currentTime().seconds >= duration - 0.5 { return }
            isPlaying = false
            externallyPausedAt = .now
            didPause()
        } else if engine.rate != 0, !isPlaying {
            isPlaying = true
            pausedAt = nil
            startSilenceMonitor()
            updateNowPlaying()
        }
    }

    func tick(_ seconds: Double) {
        guard phase == .ready, !isSeeking, seconds.isFinite else { return }
        if isLive {
            // Only a stream that really keeps playing earns new attempts.
            if isPlaying, liveRetries > 0, Date.now.timeIntervalSince(startedAt) > 30 { liveRetries = 0 }
            return
        }
        if elapsed != seconds { elapsed = seconds }
        guard isPlaying else { return }
        updateCurrentChapter()
        if abs(elapsed - lastSavedAt) >= 15 { storePosition() }
        if let active = loop.active {
            if elapsed >= active.upperBound { jump(to: active.lowerBound, remembersOrigin: false) }
            return
        }
        if case .endOfChapter(let stop) = sleepTimer, elapsed >= stop {
            sleepTimer = .off
            pause()
            return
        }
        if current?.kind == .episode, preferences.skipOutro > 0, let duration,
           duration > Double(preferences.skipOutro) * 2, elapsed >= duration - Double(preferences.skipOutro) {
            finishTrack()
        }
    }
}
