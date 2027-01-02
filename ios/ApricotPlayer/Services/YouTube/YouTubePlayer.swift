import Foundation

/// The state of YouTube's own player and the queue it was opened with. The sound
/// never goes through the audio engine, and nothing is saved.
@MainActor @Observable
final class YouTubePlayer {
    enum Phase: Equatable {
        case loading, playing, paused, ended
        case failed(String)
    }

    /// What the page with the player reports.
    enum Event: Equatable {
        case ready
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
    /// Runs a command in the page.
    @ObservationIgnored var run: (String) -> Void = { _ in }
    /// Until then the shown position is the chosen one, not a report that is already on its way.
    @ObservationIgnored private var holdUntil = ContinuousClock.now

    init(items: [YouTubeItem], startingAt index: Int = 0) {
        self.items = items
        self.index = items.indices.contains(index) ? index : 0
    }

    var current: YouTubeItem? { items.indices.contains(index) ? items[index] : nil }
    var isPlaying: Bool { phase == .playing }
    var isLive: Bool { current?.isLive ?? false }
    var hasPrevious: Bool { index > 0 }
    var hasNext: Bool { index + 1 < items.count }

    func toggle() { isPlaying ? pause() : play() }

    func play() {
        if case .failed = phase { return load() }
        run("player.playVideo()")
    }

    func pause() {
        run("player.pauseVideo()")
        if phase == .playing { phase = .paused }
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
            run("player.playVideo()")
        case .state(let value):
            switch value {
            case 1: phase = .playing
            case 2: phase = .paused
            case 0:
                phase = .ended
                if advances, hasNext { next() }
            // Buffering and a cued video change nothing that the controls show.
            default: break
            }
        case .error(let code):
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
        run("player.loadVideoById(\"\(current.key)\")")
    }

    private static func explanation(of code: Int) -> String {
        switch code {
        case 2, 100: String(localized: "Videa ni več ali pa je zaseben.")
        case 101, 150: String(localized: "Lastnik dovoli predvajanje samo na YouTubu. Odpri video na YouTubu.")
        default: String(localized: "YouTube videa ni mogel predvajati. Poskusi znova ali ga odpri na YouTubu.")
        }
    }
}
