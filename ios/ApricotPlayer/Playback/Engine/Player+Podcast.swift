import AVFoundation

/// Speed, intro and outro that the listener chose for one podcast.
extension Player {
    private func podcastRule(for track: Track) -> PodcastPlaybackRule? {
        guard track.kind == .episode, let id = PodcastEpisode.feedID(of: track.id) else { return nil }
        return podcasts.feed(id)?.playbackRule
    }

    /// The rules are needed even when no podcast screen was opened after launch.
    func loadPodcastRules() {
        guard current?.kind == .episode, !podcasts.isLoaded else { return }
        Task { await podcasts.load() }
    }

    func rate(for track: Track) -> Double {
        let rate = podcastRule(for: track)?.speed ?? preferences.rate
        return min(max(rate, PlaybackPreferences.rateRange.lowerBound), PlaybackPreferences.rateRange.upperBound)
    }

    /// The speed of the current item. A change stays with the podcast when it has a speed of its own.
    var rate: Double {
        get { current.map(rate(for:)) ?? preferences.rate }
        set { setRate(newValue) }
    }

    func setRate(_ rate: Double) {
        guard rate.isFinite else { return }
        let range = PlaybackPreferences.rateRange
        let rate = min(max((rate * 100).rounded() / 100, range.lowerBound), range.upperBound)
        if hasPodcastRate {
            setPodcastRate(rate)
        } else {
            preferences.rate = rate
        }
    }

    /// Whether the current podcast is one that can keep its own speed.
    var canSetPodcastRate: Bool { current.flatMap(podcastRule) != nil }

    var hasPodcastRate: Bool {
        get { current.flatMap(podcastRule)?.speed != nil }
        set { setPodcastRate(newValue ? rate : nil) }
    }

    private func setPodcastRate(_ rate: Double?) {
        guard let current, let id = PodcastEpisode.feedID(of: current.id) else { return }
        podcasts.configure(id) { $0.playbackRule.speed = rate }
        applyRate()
        updateNowPlaying()
    }

    /// Also called with position updates, because the podcast screen can change the speed at any time.
    func applyRate() {
        let rate = Float(effectiveRate)
        guard engine.defaultRate != rate else { return }
        cancelScheduledStart()
        engine.defaultRate = rate
        if isPlaying, phase == .ready { engine.rate = rate }
        updateNowPlaying()
    }

    var skippedOutro: Int {
        guard let current, current.kind == .episode else { return 0 }
        let own = podcastRule(for: current)?.outro ?? 0
        return own > 0 ? own : preferences.skipOutro
    }

    /// Where an episode without a saved position starts.
    func introEnd(for track: Track) -> Double {
        guard track.kind == .episode else { return 0 }
        let own = podcastRule(for: track)?.intro ?? 0
        return Double(own > 0 ? own : preferences.skipIntro)
    }
}
