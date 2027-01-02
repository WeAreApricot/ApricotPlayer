import Foundation

/// The state of YouTube's own player and the queue it was opened with. The sound
/// never goes through the audio engine, and nothing is saved.
@MainActor @Observable
final class YouTubePlayer {
    enum Phase: Equatable {
        case loading, playing, paused, ended
        case failed(String)
    }

    private enum Page { case closed, opening, ready }

    /// What the page with the player reports.
    enum Event: Equatable {
        case ready
        /// The page itself did not load or stopped working.
        case broken
        case state(Int)
        case error(Int)
        case time(position: Double, duration: Double, rate: Double)
        case rates([Double])
    }

    let items: [YouTubeItem]
    private(set) var index: Int
    private(set) var phase = Phase.loading
    private(set) var position = 0.0
    private(set) var duration = 0.0
    private(set) var rate = 1.0
    private(set) var rates: [Double] = [1]

    /// Whether the next video starts when one ends.
    @ObservationIgnored var advances = true
    /// Nothing may play while the player is covered.
    @ObservationIgnored var isActive = true { didSet { if !isActive { pause() } } }
    /// Opens the page with the player and a video.
    @ObservationIgnored var open: (String) -> Void = { _ in }
    /// Runs a command in the page.
    @ObservationIgnored var run: (String) -> Void = { _ in }
    /// The page answers only between `ready` and its failure.
    @ObservationIgnored private var page = Page.closed
    /// The video that the page was last given.
    @ObservationIgnored private var given: String?
    /// Whether that video has played. Before that, the end of a video is the end of the one before.
    @ObservationIgnored private var hasStarted = false
    /// Until then the shown position is the chosen one, not a report that is already on its way.
    @ObservationIgnored private var holdUntil = ContinuousClock.now

    /// How long the page may take before it counts as broken.
    @ObservationIgnored private let patience: Duration
    @ObservationIgnored private var attempt = 0

    init(items: [YouTubeItem], startingAt index: Int = 0, patience: Duration = .seconds(20)) {
        self.patience = patience
        self.items = items
        self.index = items.indices.contains(index) ? index : 0
    }

    var current: YouTubeItem? { items.indices.contains(index) ? items[index] : nil }
    var isPlaying: Bool { phase == .playing }
    var isLive: Bool { current?.isLive ?? false }
    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index + 1 < items.count }

    /// Opens the page for the chosen video.
    func begin() {
        guard let current else { return }
        page = .opening
        given = current.key
        hasStarted = false
        open(current.key)
        attempt += 1
        let number = attempt
        // On a weak connection a part of the page can fail without a word.
        Task { [weak self, patience] in
            try? await Task.sleep(for: patience)
            guard let self, number == attempt, page == .opening else { return }
            handle(.broken)
        }
    }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        if case .failed = phase { return load() }
        if given != current?.key { return load() }
        run("player.playVideo()")
    }

    func pause() {
        run("player.pauseVideo()")
        if phase == .playing || (phase == .loading && page == .ready) { phase = .paused }
    }

    func jump(_ seconds: Double) { seek(to: position + seconds) }

    func seek(to seconds: Double) {
        let target = max(0, duration > 0 ? min(seconds, duration) : seconds)
        position = target
        holdUntil = .now + .milliseconds(1500)
        run("player.seekTo(\(target), true)")
    }

    func setRate(_ value: Double) {
        rate = value
        run("player.setPlaybackRate(\(value))")
    }

    func previous() { show(index - 1) }

    func next() { show(index + 1) }

    func handle(_ event: Event) {
        switch event {
        case .ready:
            page = .ready
            guard isActive else { return phase = .paused }
            // Another video can be chosen before the page is ready.
            if given == current?.key { run("player.playVideo()") } else { load() }
        case .broken:
            page = .closed
            phase = .failed(Self.explanation(of: 0))
        case .state(let value):
            switch value {
            case 1:
                hasStarted = true
                if isActive { phase = .playing } else { pause() }
            case 2: phase = .paused
            case 0 where hasStarted:
                phase = .ended
                if advances, isActive, hasNext { next() }
            // Buffering and a cued video change nothing that the controls show.
            default: break
            }
        case .error(let code):
            if page == .opening { page = .closed }
            phase = .failed(Self.explanation(of: code))
        case .time(let position, let duration, let rate):
            self.duration = duration
            if ContinuousClock.now >= holdUntil { self.position = position }
            self.rate = rate
        case .rates(let values):
            rates = values.isEmpty ? [1] : values
        }
    }

    private func show(_ target: Int) {
        guard items.indices.contains(target) else { return }
        index = target
        load()
    }

    private func load() {
        guard let current else { return }
        phase = .loading
        position = 0
        duration = current.seconds ?? 0
        switch page {
        case .closed: begin()
        case .opening: break
        case .ready:
            given = current.key
            hasStarted = false
            run("player.loadVideoById(\"\(current.key)\")")
        }
    }

    private static func explanation(of code: Int) -> String {
        switch code {
        case 2, 100: String(localized: "Videa ni več ali pa je zaseben.")
        case 101, 150: String(localized: "Lastnik dovoli predvajanje samo na YouTubu. Odpri video na YouTubu.")
        default: String(localized: "YouTube videa ni mogel predvajati. Poskusi znova ali ga odpri na YouTubu.")
        }
    }
}
