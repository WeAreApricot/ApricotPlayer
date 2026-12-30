import AVFoundation

/// Features for spoken audio: speed, bookmarks, chapters, A–B repeat, sleep timer and sound processing.
extension Player {
    func addBookmark() {
        guard let current else { return }
        guard !current.isLive, !isLive else {
            announce(String(localized: "Pri tej vsebini zaznamki niso na voljo"))
            return
        }
        // The library confirms the new bookmark.
        library.bookmark(current, at: elapsed)
    }

    // MARK: Speed

    func applyPreferences(replacing old: PlaybackPreferences) {
        if preferences.volume != old.volume {
            applyVolume()
        } else {
            // Any other choice can change what follows or how it starts.
            discardStandby()
        }
        applyRate()
        if preferences.pitch != old.pitch { engine.currentItem?.audioTimePitchAlgorithm = preferences.pitch.algorithm }
        if preferences.voiceBoost != old.voiceBoost || preferences.skipsSilence != old.skipsSilence {
            processor?.gain = gain
            installProcessorIfNeeded()
            startSilenceMonitor()
        }
        if preferences.readsSubtitles != old.readsSubtitles, let item = engine.currentItem {
            outputs.setReadsSubtitles(preferences.readsSubtitles, for: item)
            if !preferences.readsSubtitles { subtitleReader.stop() }
        }
        updateNowPlaying()
    }

    // MARK: Chapters

    var currentChapter: Chapter? {
        guard let currentChapterID else { return nil }
        return chapters.first { $0.id == currentChapterID }
    }

    func updateCurrentChapter() {
        let id = chapters.last { $0.start <= elapsed + 0.05 }?.id
        guard id != currentChapterID else { return }
        currentChapterID = id
        if isAudiobookMode { updateNowPlaying() }
    }

    func openChapter(_ chapter: Chapter) {
        seek(to: chapter.start)
        resume()
    }

    func nextChapter() {
        guard let next = chapters.first(where: { $0.start > elapsed + 0.05 }) else { return }
        seek(to: next.start)
    }

    func previousChapter() {
        guard let currentChapter else { return }
        if elapsed - currentChapter.start > 3 {
            seek(to: currentChapter.start)
        } else {
            seek(to: chapters.last { $0.start < currentChapter.start }?.start ?? currentChapter.start)
        }
    }

    func loadDetails(_ generation: Int) async {
        guard let item = engine.currentItem else { return }
        let asset = item.asset
        // Missing details are normal and do not affect playback.
        let groups = (try? await asset.loadChapterMetadataGroups(bestMatchingPreferredLanguages: Locale.preferredLanguages)) ?? []
        var found: [Chapter] = []
        for group in groups where group.timeRange.start.isNumeric {
            let title = await Self.title(of: group)
            let number = found.count + 1
            found.append(Chapter(
                id: number,
                title: title ?? String(localized: "Poglavje \(number)"),
                start: group.timeRange.start.seconds,
                end: group.timeRange.end.seconds
            ))
        }
        let channels = await Self.channelCount(in: asset)
        guard !Task.isCancelled, generation == self.generation else { return }
        sound.canProcess = channels != nil
        sound.isStereo = channels == 2
        chapters = found
        updateCurrentChapter()

        let audible = try? await asset.loadMediaSelectionGroup(for: .audible)
        let legible = try? await asset.loadMediaSelectionGroup(for: .legible)
        guard !Task.isCancelled, generation == self.generation else { return }
        audibleGroup = audible
        legibleGroup = legible
        audioOptions = Self.options(in: audible)
        subtitleOptions = Self.options(in: legible)
        selectedAudio = selection(in: audible)
        selectedSubtitle = selection(in: legible)
    }

    /// Nil when the system gives no access to the sound, as with HLS streams.
    private static func channelCount(in asset: AVAsset) async -> Int? {
        guard let track = try? await asset.loadTracks(withMediaType: .audio).first else { return nil }
        let format = try? await track.load(.formatDescriptions).first
        return format?.audioStreamBasicDescription.map { Int($0.mChannelsPerFrame) } ?? 0
    }

    private static func title(of group: AVTimedMetadataGroup) async -> String? {
        let items = AVMetadataItem.metadataItems(from: group.items, filteredByIdentifier: .commonIdentifierTitle)
        guard let text = try? await items.first?.load(.stringValue) else { return nil }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    // MARK: Audio tracks and subtitles

    private static func options(in group: AVMediaSelectionGroup?) -> [MediaOption] {
        (group?.options ?? []).enumerated().map { MediaOption(id: $0.offset, name: $0.element.displayName) }
    }

    private func selection(in group: AVMediaSelectionGroup?) -> Int? {
        guard let group, let option = engine.currentItem?.currentMediaSelection.selectedMediaOption(in: group) else { return nil }
        return group.options.firstIndex(of: option)
    }

    func selectAudio(_ index: Int?) {
        guard let audibleGroup, let index, audibleGroup.options.indices.contains(index) else { return }
        engine.currentItem?.select(audibleGroup.options[index], in: audibleGroup)
        selectedAudio = index
    }

    func selectSubtitle(_ index: Int?) {
        guard let legibleGroup else { return }
        let option = index.flatMap { legibleGroup.options.indices.contains($0) ? legibleGroup.options[$0] : nil }
        engine.currentItem?.select(option, in: legibleGroup)
        selectedSubtitle = option == nil ? nil : index
        subtitleReader.stop()
    }

    // MARK: A–B repeat

    func setLoopStart() {
        guard canSeek else { return }
        loop.start = elapsed
        if let end = loop.end, end <= elapsed { loop.end = nil }
        updateLoopObserver()
        announce(String(localized: "Začetek odlomka, \(PlaybackTime.spoken(elapsed))"), short: String(localized: "Začetek"))
    }

    func setLoopEnd() {
        guard canSeek, let start = loop.start, elapsed - start >= 0.5 else { return }
        let end = elapsed
        loop.end = end
        updateLoopObserver()
        announce(String(localized: "Odlomek se ponavlja do \(PlaybackTime.spoken(end))"), short: String(localized: "Ponavljanje"))
        jump(to: start, remembersOrigin: false)
    }

    func clearLoop() {
        loop = LoopRange()
        updateLoopObserver()
    }

    /// The boundary gives an accurate end. The periodic update remains as a fallback.
    private func updateLoopObserver() {
        if let loopObserver { engine.removeTimeObserver(loopObserver) }
        loopObserver = nil
        guard let end = loop.active?.upperBound else { return }
        let time = NSValue(time: CMTime(seconds: end, preferredTimescale: 600))
        loopObserver = engine.addBoundaryTimeObserver(forTimes: [time], queue: .main) { [weak self] in
            MainActor.assumeIsolated {
                guard let self, self.phase == .ready, !self.isSeeking, let active = self.loop.active else { return }
                self.jump(to: active.lowerBound, remembersOrigin: false)
            }
        }
    }

    // MARK: Sleep timer

    func sleep(afterMinutes minutes: Int) {
        setSleepTimer(.until(.now.addingTimeInterval(Double(minutes) * 60)))
        let length = Duration.seconds(minutes * 60).formatted(.units(allowed: [.hours, .minutes], width: .wide))
        announce(String(localized: "Časovnik nastavljen, \(length)"), short: length)
    }

    func extendSleep(byMinutes minutes: Int) {
        guard case .until(let date) = sleepTimer else { return }
        setSleepTimer(.until(date.addingTimeInterval(Double(minutes) * 60)))
        announce(String(localized: "Časovnik podaljšan"), short: String(localized: "Podaljšano"))
    }

    func sleepAtChapterEnd() {
        guard let currentChapter else { return }
        setSleepTimer(.endOfChapter(stopAt: currentChapter.end))
    }

    /// Keeps the stop at the end of the chapter that is actually playing after a jump.
    func updateChapterTimer() {
        guard case .endOfChapter = sleepTimer, let currentChapter else { return }
        sleepTimer = .endOfChapter(stopAt: currentChapter.end)
    }

    func setSleepTimer(_ timer: SleepTimer) {
        sleepTask?.cancel()
        sleepTask = nil
        sleepGain = 1
        applyVolume()
        sleepTimer = timer
        guard case .until(let deadline) = timer else { return }
        sleepTask = Task { await runSleepTimer(until: deadline) }
    }

    private func runSleepTimer(until deadline: Date) async {
        let fade = preferences.fadesBeforeSleep ? 10.0 : 0
        do {
            try await Task.sleep(for: .seconds(max(deadline.timeIntervalSinceNow - fade, 0)))
            while fade > 0, deadline.timeIntervalSinceNow > 0 {
                sleepGain = Float(min(max(deadline.timeIntervalSinceNow / fade, 0), 1))
                applyVolume()
                try await Task.sleep(for: .milliseconds(200))
            }
        } catch {
            return
        }
        pause()
        sleepGain = 1
        applyVolume()
        sleepTimer = .off
        sleepTask = nil
    }

    // MARK: Sound processing

    var gain: Float { Float(pow(10, Double(preferences.voiceBoost) / 20)) }

    /// Adds processing only when a setting needs it, so ordinary playback stays untouched.
    func installProcessorIfNeeded() {
        refreshSoundStatus()
        guard needsProcessor(isLocal: isLocalFile), processor == nil, phase == .ready, let item = engine.currentItem else { return }
        let generation = generation
        let processor = AudioProcessor(gain: gain)
        self.processor = processor
        applySound()
        Task {
            // Known before the sound is processed, so the level does not change twice.
            await loadReplayGain()
            let tracks = (try? await item.asset.loadTracks(withMediaType: .audio)) ?? []
            guard generation == self.generation else { return }
            let mix = processor.makeMix(for: tracks)
            guard !mix.inputParameters.isEmpty else {
                sound.status = .unavailable
                sound.canProcess = false
                return
            }
            item.audioMix = mix
        }
    }

    /// Jumps over long pauses in a local recording and leaves a short natural one.
    /// Speeding through them instead can leave the system's time stretching without sound.
    func startSilenceMonitor() {
        silenceTask?.cancel()
        guard preferences.skipsSilence, isLocalFile, isPlaying, phase == .ready, !isLive,
              let url = (engine.currentItem?.asset as? AVURLAsset)?.url else { return }
        silenceTask = Task { await skipPauses(in: url) }
    }

    private func skipPauses(in url: URL) async {
        let window = 60.0
        let kept = 0.2
        var scanned = 0.0...0.0
        var pauses: [ClosedRange<Double>] = []
        while !Task.isCancelled, isPlaying, phase == .ready, let duration {
            let now = engine.currentTime().seconds
            // The next window opens early, so a pause at its edge is always seen whole.
            if !scanned.contains(now) || (scanned.upperBound < duration && now > scanned.upperBound - window / 4) {
                let end = min(now + window, duration)
                guard end > now else { return }
                // Without a readable recording there is nothing to skip, and playback continues unchanged.
                guard let found = try? await SilenceScanner.pauses(in: url, from: now, to: end) else { return }
                pauses = found
                scanned = now...end
                continue
            }
            let target = pauses.first { $0.contains(now - kept) }.map { $0.upperBound - kept }
            if let target, target - now > 0.2, !isSeeking, outgoing == nil, loop.active.map({ $0.contains(target) }) ?? true {
                elapsed = target
                performSeek(to: target)
            }
            do { try await Task.sleep(for: .milliseconds(50)) } catch { return }
        }
    }
}
