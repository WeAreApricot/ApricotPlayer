import AVFoundation

/// Changes to the next item without a pause, with or without an overlap.
///
/// The next item opens early in a second engine. With an overlap both engines sound for a while. Without it the second
/// one gets the exact time at which the first ends. Anything that changes the plan closes the second engine,
/// and the ordinary opening remains.
extension Player {
    /// The end of what will be heard: the outro of an episode is not.
    var playableEnd: Double? {
        guard let duration else { return nil }
        let outro = Double(skippedOutro)
        return outro > 0 && duration > outro * 2 ? duration - outro : duration
    }

    // MARK: Following playback

    /// Called with every position update while the sound plays.
    func followHandover() {
        guard let entry = followingEntry, let end = playableEnd else {
            discardStandby()
            return
        }
        let remaining = (end - elapsed) / effectiveRate
        let wanted = preferences.crossfades ? Double(preferences.crossfadeSeconds) : 0
        if let standby, standby.entryID != entry.id { discardStandby() }
        guard let standby else {
            if remaining <= wanted + 15 { prepareStandby(entry) }
            return
        }
        guard standby.isReady else { return }
        let incoming = (standby.duration - standby.start) / rate(for: entry.track)
        if let length = Crossfade.length(wanted: wanted, outgoing: end / effectiveRate, incoming: incoming) {
            // Positions arrive twice a second, so the fade starts at the nearest one and lasts to the end.
            if remaining <= length + 0.25, remaining > 0 { finishTrack(fading: remaining) }
        } else if remaining <= 1.5, end == duration {
            schedule(standby, rate: rate(for: entry.track))
        }
    }

    /// The entry that follows by itself. Nil when playback must stop, repeat or open the item in the usual way.
    private var followingEntry: QueueEntry? {
        guard phase == .ready, isPlaying, !isLive, !isVideo, loop.active == nil,
              preferences.advancesAutomatically, preferences.repeatMode != .one else { return nil }
        switch sleepTimer {
        case .endOfTrack, .endOfChapter: return nil
        case .off, .until: break
        }
        guard let id = queue.nextID(wrapping: preferences.repeatMode == .all), id != rejectedEntry,
              let index = queue.index(of: id) else { return nil }
        let entry = queue.entries[index]
        return entry.track.isLive ? nil : entry
    }

    // MARK: Preparing

    private func prepareStandby(_ entry: QueueEntry) {
        let track = entry.track
        // The position of the item that is ending does not belong to its next occurrence.
        let start = track.id == current?.id ? introEnd(for: track) : startPosition(for: track)
        let standby = StandbyItem(entryID: entry.id, start: start, engine: makeEngine())
        self.standby = standby
        applyVolume()
        standby.task = Task {
            do {
                let (asset, isLocal) = try await standbyAsset(for: track, in: standby)
                try Task.checkCancellation()
                let item = AVPlayerItem(asset: asset)
                item.audioTimePitchAlgorithm = preferences.pitch.algorithm
                try await standby.open(item, isLocal: isLocal)
                try await prepareSound(of: standby, item: item)
                try await standby.preroll(at: Float(rate(for: track)))
            } catch {
                guard !Task.isCancelled, standby === self.standby else { return }
                rejectedEntry = entry.id
                discardStandby()
            }
        }
    }

    /// Only media that needs no message to the listener. Everything else is opened, and explained, in its turn.
    private func standbyAsset(for track: Track, in standby: StandbyItem) async throws -> (AVAsset, isLocal: Bool) {
        if track.needsPreparedFile {
            let file = try await LocalAudio.open(track, library: library)
            try Task.checkCancellation()
            let root = file.scope ?? file.url
            if root.startAccessingSecurityScopedResource() { standby.scopedURL = root }
            return (try await Self.asset(for: file), true)
        }
        // Opening it early would mean another request to AudioVault, perhaps in vain.
        if let part = streamedVaultPart(of: track) {
            guard let file = vault.cache.recording(part) else { throw StandbyItem.Unsuitable() }
            return (mediaAsset(for: track, at: file), true)
        }
        let url = library.resolvedURL(for: track)
        // An address with a login or without HTTPS is first checked by `StreamOpener`.
        let isPublic = url.isSecure && !url.holdsCredentials && !IPTVResolver.handles(track)
        guard url.isFileURL || isPublic else { throw StandbyItem.Unsuitable() }
        if url.isFileURL {
            if url.startAccessingSecurityScopedResource() { standby.scopedURL = url }
            guard FileManager.default.isReadableFile(atPath: url.path(percentEncoded: false)) else { throw StandbyItem.Unsuitable() }
        }
        return (mediaAsset(for: track, at: url), url.isFileURL)
    }

    /// The sound is ready before the item starts, so its level never changes in the middle.
    private func prepareSound(of standby: StandbyItem, item: AVPlayerItem) async throws {
        guard needsProcessor(isLocal: standby.isLocalFile) else { return }
        if standby.isLocalFile, sound.value.replayGain != .off {
            standby.tags = await ReplayGainReader.tags(in: item.asset)
        }
        let tracks = try await item.asset.loadTracks(withMediaType: .audio)
        try Task.checkCancellation()
        let processor = AudioProcessor(gain: gain)
        apply(sound.value, tags: standby.tags, isLocal: standby.isLocalFile, to: processor)
        let mix = processor.makeMix(for: tracks)
        guard !mix.inputParameters.isEmpty else { return }
        item.audioMix = mix
        standby.processor = processor
    }

    /// Gives the prepared engine the time at which the current sound ends.
    private func schedule(_ standby: StandbyItem, rate: Double) {
        guard !standby.isScheduled, pauseFade == nil, engine.timeControlStatus == .playing,
              let item = engine.currentItem, item.duration.isNumeric, let timebase = item.timebase else { return }
        let end = timebase.convertTime(item.duration, to: CMClockGetHostTimeClock())
        guard end.isNumeric else { return }
        standby.isScheduled = true
        standby.engine.automaticallyWaitsToMinimizeStalling = false
        standby.engine.setRate(Float(rate), time: CMTime(seconds: standby.start, preferredTimescale: 600), atHostTime: end)
    }

    func discardStandby() {
        standby?.close()
        standby = nil
    }

    /// A pause, a jump or another plan makes the exact start wrong. The item is prepared again when it is still needed.
    func cancelScheduledStart() {
        if standby?.isScheduled == true { discardStandby() }
    }

    /// Returns the prepared item when it still matches the plan.
    func takeStandby(for id: UUID) -> StandbyItem? {
        guard let standby, let track = queue.index(of: id).map({ queue.entries[$0].track }) else { return nil }
        guard standby.isReady, standby.entryID == id, abs(standby.requestedStart - startPosition(for: track)) < 0.01 else {
            discardStandby()
            return nil
        }
        self.standby = nil
        return standby
    }

    // MARK: Changing

    /// Continues with an item that is already open.
    func adopt(_ standby: StandbyItem, fading seconds: Double) {
        guard let item = standby.item else { return }
        resetItem()
        releaseEngine(fading: seconds)
        incomingGain = seconds > 0 ? 0 : 1
        installEngine(standby.engine)
        scopedURL = standby.scopedURL
        processor = standby.processor
        isLocalFile = standby.isLocalFile
        queue.select(standby.entryID)
        prepareIdle()
        elapsed = standby.start
        phase = .ready
        isPlaying = true
        observe(item)
        outputs.attach(to: item, readsSubtitles: preferences.readsSubtitles)
        updateDuration()
        lastSavedAt = elapsed
        refreshSoundStatus()
        sound.tags = standby.tags
        startEngine()
        engine.automaticallyWaitsToMinimizeStalling = true
        if seconds > 0 { runCrossfade() }
        opened()
    }

    /// Previous and Next with an overlap: the old item keeps playing until the new one is open.
    func fadeOver(to id: UUID) {
        let remaining = playableEnd.map { ($0 - elapsed) / effectiveRate } ?? 0
        let seconds = min(Double(preferences.crossfadeSeconds), max(remaining, 0.1))
        if let standby = takeStandby(for: id) {
            adopt(standby, fading: seconds)
            return
        }
        resetItem()
        releaseEngine(fading: seconds)
        incomingGain = 0
        installEngine(makeEngine())
        queue.select(id)
        load(autoplay: true, at: nil, keepsOutgoing: true)
        if outgoing != nil { runCrossfade() }
    }

    func fadesOver(to id: UUID) -> Bool {
        guard preferences.crossfades, preferences.crossfadesManually, phase == .ready, isPlaying, !isLive, !isVideo,
              let index = queue.index(of: id) else { return false }
        let track = queue.entries[index].track
        // Two recordings from AudioVault do not arrive at the same time.
        if let part = streamedVaultPart(of: track), vault.cache.recording(part) == nil { return false }
        return !track.isLive
    }

    /// Hands the current engine to the fade, or closes it.
    private func releaseEngine(fading seconds: Double) {
        endCrossfade()
        let old = OutgoingItem(engine: engine, scopedURL: scopedURL, seconds: seconds)
        scopedURL = nil
        if seconds > 0 { outgoing = old } else { old.close() }
    }

    // MARK: Overlap

    /// Follows the position of the new item, so a pause or a wait for data also holds the fade.
    private func runCrossfade() {
        crossfadeTask = Task {
            let clock = ContinuousClock()
            let begin = clock.now
            var origin: Double?
            while let outgoing {
                if phase == .ready {
                    let now = engine.currentTime().seconds
                    let start = origin ?? now
                    origin = start
                    let incoming = duration.map { ($0 - start) / effectiveRate / 2 } ?? outgoing.seconds
                    let length = max(min(outgoing.seconds, incoming), 0.1)
                    let progress = (now - start) / effectiveRate / length
                    let gains = Crossfade.gains(at: progress)
                    outgoing.gain = gains.outgoing
                    incomingGain = gains.incoming
                    applyVolume()
                    if progress >= 1 { break }
                } else if clock.now - begin > .seconds(15) {
                    // The new item does not open. The old one must not play on as if nothing happened.
                    break
                }
                do { try await Task.sleep(for: .milliseconds(isPlaying ? 20 : 200)) } catch { return }
            }
            endCrossfade()
        }
    }

    /// Closes the old item and gives the new one its full level.
    func endCrossfade() {
        crossfadeTask?.cancel()
        crossfadeTask = nil
        guard outgoing != nil || incomingGain != 1 else { return }
        outgoing?.close()
        outgoing = nil
        incomingGain = 1
        applyVolume()
    }

    // MARK: Engines

    func makeEngine() -> AVPlayer {
        let new = AVPlayer()
        new.isMuted = engine.isMuted
        new.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        return new
    }

    func installEngine(_ new: AVPlayer) {
        engineObservations.removeAll()
        if let timeObserver { engine.removeTimeObserver(timeObserver) }
        outputs = PlaybackOutputs()
        engine = new
        observeEngine()
        applyVolume()
    }
}
