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
        timeObserver = engine.addPeriodicTimeObserver(forInterval: CMTime(value: 1, timescale: 2), queue: .main) { [weak self, weak engine] time in
            MainActor.assumeIsolated {
                // One last position of the previous item can arrive after the change to the next one.
                guard let self, self.engine === engine else { return }
                self.tick(time.seconds)
            }
        }
        outputs.onStreamTitle = { [weak self] title in
            guard let self, streamTitle != title else { return }
            streamTitle = title
            updateNowPlaying()
            songChanged(to: title)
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
        if isBuffering { cancelScheduledStart() }
    }

    /// Follows changes made outside this class, such as the video controls or a system pause.
    private func engineRateChanged() {
        guard phase == .ready else { return }
        if engine.rate == 0, isPlaying {
            // Reaching the end also sets the rate to zero. That event is handled separately.
            if restartsAfterSeek { return }
            if let duration, engine.currentTime().seconds >= duration - 0.5 { return }
            isPlaying = false
            externallyPausedAt = .now
            outgoing?.engine.pause()
            didPause()
        } else if engine.rate != 0, !isPlaying, pauseFade == nil {
            isPlaying = true
            pausedAt = nil
            outgoing?.engine.play()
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
        applyRate()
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
        followHandover()
        // Without an overlap the outro ends here. With one, the item has already changed.
        guard phase == .ready, let duration, let end = playableEnd, end < duration, elapsed >= end else { return }
        finishTrack()
    }
}
