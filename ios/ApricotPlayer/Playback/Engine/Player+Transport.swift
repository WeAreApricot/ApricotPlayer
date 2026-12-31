import AVFoundation

extension Player {
    /// Starts a track. Entries added to the queue by hand stay up next.
    func play(_ track: Track, at seconds: Double? = nil) {
        if current?.id == track.id {
            if let seconds, seconds.isFinite {
                if phase == .ready {
                    seek(to: seconds)
                } else {
                    // Loading finishes at the newest requested position.
                    elapsed = max(seconds, 0)
                }
            }
            resume()
            return
        }
        playAll([track], startingAt: 0, at: seconds)
    }

    func playAll(_ tracks: [Track], startingAt index: Int = 0) {
        playAll(tracks, startingAt: index, at: nil)
    }

    private func playAll(_ tracks: [Track], startingAt index: Int, at seconds: Double?) {
        guard !tracks.isEmpty else { return }
        savePosition()
        queue.replace(with: library.latest(tracks), startingAt: index)
        liveRetries = 0
        load(autoplay: true, at: seconds)
    }

    func toggle() {
        if isPlaying { pauseSoftly() } else { resume() }
    }

    func resume() {
        guard current != nil else { return }
        switch phase {
        case .idle, .failed:
            liveRetries = 0
            load(autoplay: true, at: elapsed > 0 ? elapsed : nil)
        case .loading:
            guard activateSession() else { return }
            isPlaying = true
            outgoing?.engine.play()
        case .ready:
            guard !isPlaying else { return }
            let pause = pausedAt.map { Date.now.timeIntervalSince($0) } ?? 0
            if isLive, pause > 10 {
                // An old live buffer would continue in the past.
                load(autoplay: true, at: nil)
                return
            }
            guard activateSession() else { return }
            // A pause in the middle of an overlap continues exactly there.
            if pause > 5, outgoing == nil { rewindAfterPause() }
            isPlaying = true
            startEngine(fading: true)
        }
        updateNowPlaying()
    }

    func pause() {
        resumesAfterInterruption = false
        retryTask?.cancel()
        guard isPlaying else {
            // Only its fade is still running.
            if pauseFade != nil {
                pauseEngines()
                endPauseFade()
            }
            return
        }
        isPlaying = false
        isBuffering = false
        pauseEngines()
        if phase != .loading { backgroundTime.end() }
        didPause()
    }

    /// Stops playback and closes the media. The queue and the position stay, so it can be resumed later.
    func stop() {
        savePosition()
        let position = elapsed
        setSleepTimer(.off)
        closeItem()
        isPlaying = false
        resumesAfterInterruption = false
        prepareIdle()
        if !isLive, preferences.remembersPosition { elapsed = position }
        nowPlaying.clear()
        remote.disable()
        deactivateSession()
    }

    func next() {
        if moveToNextChapter() { return }
        guard let id = queue.nextID(wrapping: preferences.repeatMode == .all) else { return }
        change(to: id, autoplay: isPlaying)
    }

    /// Returns to the beginning first, then to the preceding entry.
    func previous() {
        if moveToPreviousChapter() { return }
        if canSeek, elapsed > 3 {
            seek(to: 0)
        } else if let id = queue.previousID(wrapping: preferences.repeatMode == .all) {
            change(to: id, autoplay: isPlaying)
        } else if canSeek {
            seek(to: 0)
        }
    }

    func change(to id: UUID, autoplay: Bool) {
        savePosition()
        liveRetries = 0
        if autoplay, fadesOver(to: id) {
            fadeOver(to: id)
            return
        }
        queue.select(id)
        open(autoplay: autoplay)
    }

    /// Opens the selected entry now, or leaves it waiting without network use.
    func open(autoplay: Bool, at seconds: Double? = nil) {
        if autoplay {
            load(autoplay: true, at: seconds)
        } else {
            closeItem()
            isPlaying = false
            prepareIdle()
            updateNowPlaying()
        }
    }

    // MARK: Seeking

    func seek(to seconds: Double) {
        guard seconds.isFinite, canSeek else { return }
        jump(to: seconds, remembersOrigin: true)
    }

    func skipForward() { seek(to: elapsed + Double(preferences.skipForward)) }
    func skipBack() { seek(to: elapsed - Double(preferences.skipBack)) }

    func undoJump() {
        guard let undoPosition else { return }
        let origin = elapsed
        lastJump = nil
        jump(to: undoPosition, remembersOrigin: false)
        self.undoPosition = origin
    }

    func jump(to seconds: Double, remembersOrigin: Bool) {
        let target = min(max(seconds, 0), duration ?? .greatestFiniteMagnitude)
        if remembersOrigin {
            // Several quick jumps count as one, so undo returns to where the listener really was.
            if undoPosition == nil || lastJump.map({ Date.now.timeIntervalSince($0) > 3 }) ?? true {
                undoPosition = elapsed
            }
            lastJump = .now
        }
        endCrossfade()
        if let active = loop.active, !active.contains(target) { clearLoop() }
        elapsed = target
        updateCurrentChapter()
        updateChapterTimer()
        storePosition()
        if phase == .ready { performSeek(to: target) }
        updateNowPlaying()
    }

    /// Runs one seek at a time and always finishes at the newest target.
    func performSeek(to seconds: Double, restarting: Bool = false) {
        cancelScheduledStart()
        seekTarget = seconds
        if restarting { restartsAfterSeek = true }
        guard !isSeeking else { return }
        isSeeking = true
        let generation = generation
        Task {
            while let target = seekTarget {
                seekTarget = nil
                await seekEngine(to: target)
                guard generation == self.generation else { return }
            }
            isSeeking = false
            // AVPlayer can still be stopped at the end until the seek completes.
            if restartsAfterSeek, isPlaying { startEngine() }
            restartsAfterSeek = false
            updateNowPlaying()
        }
    }

    func seekEngine(to seconds: Double) async {
        let tolerance = isLocalFile ? .zero : CMTime(value: 1, timescale: 4)
        _ = await engine.seek(
            to: CMTime(seconds: seconds, preferredTimescale: 600),
            toleranceBefore: tolerance,
            toleranceAfter: tolerance
        )
    }

    private func rewindAfterPause() {
        guard canSeek, preferences.rewindAfterPause > 0, elapsed > 0 else { return }
        let earliest = loop.active?.lowerBound ?? 0
        jump(to: max(elapsed - Double(preferences.rewindAfterPause), earliest), remembersOrigin: false)
    }

    // MARK: Position

    func savePosition() {
        guard phase == .ready else { return }
        storePosition()
    }

    func storePosition() {
        guard let current, !isLive else { return }
        lastSavedAt = elapsed
        // The beginning is the same as having no position.
        clearLegacyPosition(for: current)
        library.positions[current.id] = elapsed < 1 ? nil : elapsed
    }

    func clearLegacyPosition(for track: Track) {
        if track.kind == .episode, let url = SyncAddress.portable(track.url.absoluteString),
           url != track.id, library.positions[url] != nil { library.positions[url] = nil }
    }

    func startPosition(for track: Track) -> Double {
        let legacy = track.kind == .episode ? SyncAddress.portable(track.url.absoluteString) : nil
        if preferences.remembersPosition,
           let saved = library.positions[track.id] ?? legacy.flatMap({ library.positions[$0] }),
           saved.isFinite, saved > 0 { return saved }
        return introEnd(for: track)
    }
}
