import AVFoundation

extension Player {
    /// Shows the selected entry without opening it.
    func prepareIdle() {
        phase = .idle
        elapsed = current.map(startPosition) ?? 0
        duration = current?.duration
        isLive = current?.isLive ?? false
    }

    /// - Parameter keepsOutgoing: The previous item still sounds and fades out once this one is open.
    func load(autoplay: Bool, at seconds: Double?, keepsOutgoing: Bool = false) {
        if keepsOutgoing { resetItem() } else { closeItem() }
        guard let track = current else { return }
        prepareIdle()
        if let seconds, seconds.isFinite { elapsed = max(seconds, 0) }
        isPlaying = false
        if autoplay, !activateSession() {
            endCrossfade()
            return
        }
        loadPodcastRules()
        phase = .loading
        isPlaying = autoplay
        backgroundTime.begin()

        if IPTVResolver.handles(track) {
            openStream(track)
        } else if let part = streamedVaultPart(of: track) {
            openVault(part)
        } else if track.needsPreparedFile {
            prepareFile(track)
        } else {
            openItem(for: track)
        }
        updateNowPlaying()
    }

    private func openItem(for track: Track) {
        let url = library.resolvedURL(for: track)
        guard url.isFileURL else {
            openStream(track)
            return
        }
        // Balanced only when this player really opened the access.
        if url.startAccessingSecurityScopedResource() { scopedURL = url }
        guard FileManager.default.isReadableFile(atPath: url.path(percentEncoded: false)) else {
            fail(text: String(localized: "Datoteka »\(track.title)« ni več dosegljiva. Ponovno jo izberi v knjižnici."))
            return
        }
        openAsset(mediaAsset(for: track, at: url), isLocal: true)
    }

    /// The only place that decides how media is requested. An item opened early uses it too.
    func mediaAsset(for track: Track, at url: URL, request: StreamRequest? = nil) -> AVURLAsset {
        var options = request?.assetOptions ?? [:]
        // Exact timing matters for bookmarks in long local files. Remote media opens without extra reading.
        options[AVURLAssetPreferPreciseDurationAndTimingKey] = url.isFileURL
        let asset = AVURLAsset(url: url, options: options)
        podcasts.mediaLogin(for: track, at: url)?.attach(to: asset)
        return asset
    }

    func openAsset(_ asset: AVAsset, isLocal: Bool) {
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = preferences.pitch.algorithm
        observe(item)
        outputs.attach(to: item, readsSubtitles: preferences.readsSubtitles)
        isLocalFile = isLocal
        engine.replaceCurrentItem(with: item)
    }

    func closeItem() {
        endCrossfade()
        discardStandby()
        resetItem()
        if engine.currentItem != nil {
            engine.pause()
            engine.replaceCurrentItem(with: nil)
        }
        scopedURL?.stopAccessingSecurityScopedResource()
        scopedURL = nil
    }

    /// Forgets everything known about the item, but leaves its engine alone.
    func resetItem() {
        generation += 1
        retryTask?.cancel()
        prepareTask?.cancel()
        watchTask?.cancel()
        stream = nil
        isStreamChecked = false
        detailsTask?.cancel()
        silenceTask?.cancel()
        itemObservations.removeAll()
        clearLoop()
        subtitleReader.stop()
        endPauseFade()
        rejectedEntry = nil
        processor = nil
        audibleGroup = nil
        legibleGroup = nil
        isPreparing = false
        isSeeking = false
        restartsAfterSeek = false
        seekTarget = nil
        pausedAt = nil
        undoPosition = nil
        lastJump = nil
        lastSavedAt = 0
        isBuffering = false
        isVideo = false
        errorText = nil
        streamTitle = nil
        chapters = []
        currentChapterID = nil
        audioOptions = []
        subtitleOptions = []
        selectedAudio = nil
        selectedSubtitle = nil
        backgroundTime.end()
    }

    func itemStatusChanged(_ generation: Int) {
        guard generation == self.generation, let item = engine.currentItem else { return }
        switch item.status {
        case .readyToPlay:
            guard phase == .loading, !isPreparing else { return }
            isPreparing = true
            updateDuration()
            Task { await finishLoading(generation) }
        case .failed:
            fail(item.error)
        default:
            break
        }
    }

    private func finishLoading(_ generation: Int) async {
        if canSeek {
            if let duration, elapsed >= duration - 1 { elapsed = 0 }
            var reached = 0.0
            // The listener may choose another position while the first one is still opening.
            while elapsed != reached {
                reached = elapsed
                await seekEngine(to: reached)
                guard generation == self.generation else { return }
            }
        } else {
            elapsed = 0
        }
        guard generation == self.generation, current != nil else { return }
        phase = .ready
        lastSavedAt = elapsed
        if isPlaying { startEngine() } else { pausedAt = .now }
        opened()
    }

    /// The media is open and, when wanted, already playing.
    func opened() {
        if let current { library.record(current) }
        streamOpened()
        let generation = generation
        backgroundTime.end()
        updateNowPlaying()
        installProcessorIfNeeded()
        detailsTask = Task { await loadDetails(generation) }
    }

    func updateDuration() {
        guard let item = engine.currentItem, item.status == .readyToPlay else { return }
        let seconds = item.duration.seconds
        if item.duration.isIndefinite {
            isLive = true
            duration = nil
        } else if seconds.isFinite, seconds > 0 {
            // Radio stays live even when a server reports a length.
            if current?.kind != .radio { isLive = false }
            if duration != seconds { duration = seconds }
        }
        updateNowPlaying()
    }

    func startEngine(fading: Bool = false) {
        guard phase == .ready else { return }
        pausedAt = nil
        startedAt = .now
        engine.defaultRate = Float(effectiveRate)
        if fading { fadeIn() } else { endPauseFade() }
        // An item that followed without a pause is already running.
        if engine.rate != engine.defaultRate { engine.play() }
        outgoing?.engine.play()
        startSilenceMonitor()
        updateNowPlaying()
    }

    func didPause() {
        cancelScheduledStart()
        pausedAt = .now
        silenceTask?.cancel()
        subtitleReader.stop()
        savePosition()
        updateNowPlaying()
    }

    func retry() {
        guard phase == .failed else { return }
        resume()
    }

    func fail(_ error: (any Error)?) {
        guard let current else { return }
        if recoverStream(after: error) { return }
        if let failure = vaultFailure {
            fail(text: failure.localizedDescription)
            return
        }
        if (error as? URLError)?.code == .appTransportSecurityRequiresSecureConnection {
            fail(text: String(localized: "Za predvajanje je potrebna varna povezava HTTPS."))
            return
        }
        if isLive, isPlaying, liveRetries < 3 {
            reconnect()
            return
        }
        let offline: [URLError.Code] = [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost]
        if let code = (error as? URLError)?.code, offline.contains(code) {
            fail(text: String(localized: "Povezave za »\(current.title)« ni bilo mogoče vzpostaviti. Preveri omrežje in poskusi znova."))
        } else {
            fail(text: String(localized: "»\(current.title)« ni bilo mogoče predvajati. Vir morda ni dosegljiv ali njegova oblika ni podprta."))
        }
    }

    /// The open player shows the error itself, so the app must not repeat it after the player closes.
    func acknowledgeError() {
        guard let errorText, library.message == errorText else { return }
        library.message = nil
        announce(errorText)
    }

    func fail(text: String) {
        savePosition()
        endCrossfade()
        discardStandby()
        engine.pause()
        silenceTask?.cancel()
        phase = .failed
        isPlaying = false
        isBuffering = false
        errorText = text
        library.message = text
        backgroundTime.end()
        updateNowPlaying()
    }

    /// A dropped live stream gets three attempts with growing pauses, then reports the error.
    func reconnect() {
        liveRetries += 1
        // Idle means that resuming during the wait opens the stream again at once.
        phase = .idle
        let delay = Duration.seconds(1 << liveRetries)
        isBuffering = true
        backgroundTime.begin()
        let generation = generation
        retryTask = Task {
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled, generation == self.generation, isPlaying else { return }
            load(autoplay: true, at: nil)
        }
    }

    func itemEnded(_ generation: Int) {
        guard generation == self.generation, phase == .ready else { return }
        if isLive {
            fail(nil)
            return
        }
        if let active = loop.active {
            jump(to: active.lowerBound, remembersOrigin: false)
            isPlaying = true
            startEngine()
            return
        }
        finishTrack()
    }

    /// Completes the current entry and decides what follows. With a fade its last seconds still sound over the next one.
    func finishTrack(fading seconds: Double = 0) {
        guard let current else { return }
        podcasts.playbackFinished(current)
        library.finishedListening(to: current)
        elapsed = 0
        clearLegacyPosition(for: current)
        library.positions[current.id] = nil
        let sleeps = switch sleepTimer {
        case .endOfTrack, .endOfChapter: true
        case .off, .until: false
        }
        if sleeps { sleepTimer = .off }
        let continues = !sleeps && preferences.advancesAutomatically

        if preferences.repeatMode == .one, !sleeps {
            restart(playing: true)
        } else if let id = queue.nextID(wrapping: preferences.repeatMode == .all) {
            // The finished position is already cleared and must not be saved again.
            phase = .idle
            if continues, let standby = takeStandby(for: id) {
                adopt(standby, fading: seconds)
                return
            }
            queue.select(id)
            open(autoplay: continues)
        } else {
            restart(playing: false)
        }
    }

    private func restart(playing: Bool) {
        isPlaying = playing
        undoPosition = nil
        if !playing { engine.pause() }
        performSeek(to: 0, restarting: playing)
        updateCurrentChapter()
        if !playing {
            silenceTask?.cancel()
            pausedAt = .now
            updateNowPlaying()
        }
    }
}
