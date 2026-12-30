import AVFoundation
import Observation

/// The app's single playback session. Create one instance and share it through the environment.
@MainActor
@Observable
final class Player {
    // MARK: Shared state

    /// Stored separately from the queue, so views showing the track do not update on every queue edit.
    private(set) var current: Track?
    /// True while playback is wanted, including short waits for data.
    var isPlaying = false
    var elapsed = 0.0
    var duration: Double?
    var phase = PlaybackPhase.idle
    var isBuffering = false
    var isVideo = false
    /// Starts from the track and follows the opened media, because IPTV also carries films and an ordinary link may be endless.
    var isLive = false
    var errorText: String?
    var streamTitle: String?

    var chapters: [Chapter] = []
    var currentChapterID: Int?
    var audioOptions: [MediaOption] = []
    var subtitleOptions: [MediaOption] = []
    var selectedAudio: Int?
    var selectedSubtitle: Int?

    var sleepTimer = SleepTimer.off
    var loop = LoopRange()
    /// Position before the last jump, available for undo.
    var undoPosition: Double?

    var queue = PlaybackQueue() {
        didSet {
            guard queue != oldValue else { return }
            let track = queue.currentEntry?.track
            if queue.currentEntry?.id != oldValue.currentEntry?.id, case .endOfChapter = sleepTimer {
                setSleepTimer(.off)
            }
            if track != current { current = track }
            persistQueue()
        }
    }

    var preferences: PlaybackPreferences {
        didSet {
            guard preferences != oldValue else { return }
            preferences.save(to: defaults)
            applyPreferences(replacing: oldValue)
        }
    }

    var canSeek: Bool { current != nil && !isLive && (duration ?? 0) > 0 }
    var canGoNext: Bool { queue.nextID(wrapping: preferences.repeatMode == .all) != nil }
    var canGoPrevious: Bool { canSeek || queue.previousID(wrapping: preferences.repeatMode == .all) != nil }
    var effectiveRate: Double { isLive ? 1 : preferences.rate }

    // MARK: Engine internals

    let library: Library
    let sound: SoundSettings
    var engine = AVPlayer()
    @ObservationIgnored var timeObserver: Any?
    @ObservationIgnored let store: PlaybackSessionStore
    @ObservationIgnored let defaults: UserDefaults
    @ObservationIgnored let nowPlaying = NowPlayingCenter()
    @ObservationIgnored let remote = RemoteCommands()
    @ObservationIgnored var outputs = PlaybackOutputs()
    @ObservationIgnored var subtitleReader = SubtitleReader()
    @ObservationIgnored let backgroundTime = BackgroundTime()

    /// Changes with every opened item. Late callbacks from an older item compare it and stop.
    @ObservationIgnored var generation = 0
    @ObservationIgnored var queueRevision = 0
    @ObservationIgnored var itemObservations: [NSKeyValueObservation] = []
    @ObservationIgnored var engineObservations: [NSKeyValueObservation] = []
    @ObservationIgnored var loopObserver: Any?
    @ObservationIgnored var scopedURL: URL?
    @ObservationIgnored var isLocalFile = false
    @ObservationIgnored var isPreparing = false
    @ObservationIgnored var isSeeking = false
    @ObservationIgnored var seekTarget: Double?
    @ObservationIgnored var pausedAt: Date?
    @ObservationIgnored var startedAt = Date.distantFuture
    @ObservationIgnored var externallyPausedAt: Date?
    @ObservationIgnored var resumesAfterInterruption = false
    @ObservationIgnored var lastJump: Date?
    @ObservationIgnored var lastSavedAt = 0.0
    @ObservationIgnored var liveRetries = 0
    @ObservationIgnored var retryTask: Task<Void, Never>?
    @ObservationIgnored var prepareTask: Task<Void, Never>?
    @ObservationIgnored var detailsTask: Task<Void, Never>?
    @ObservationIgnored var sleepTask: Task<Void, Never>?
    @ObservationIgnored var silenceTask: Task<Void, Never>?
    @ObservationIgnored var processor: AudioProcessor?
    @ObservationIgnored var audibleGroup: AVMediaSelectionGroup?
    @ObservationIgnored var legibleGroup: AVMediaSelectionGroup?

    convenience init(library: Library) {
        self.init(library: library, store: PlaybackSessionStore(), defaults: .standard)
    }

    init(library: Library, store: PlaybackSessionStore, defaults: UserDefaults) {
        self.library = library
        self.store = store
        self.defaults = defaults
        sound = SoundSettings(defaults: defaults)
        preferences = PlaybackPreferences.load(from: defaults)
        sound.onChange = { [weak self] in self?.soundChanged() }
        if let saved = store.load() { queue = saved }
        engine.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        observeEngine()
        observeSystem()
        prepareIdle()
    }

    private func persistQueue() {
        queueRevision += 1
        let snapshot = queue
        let revision = queueRevision
        Task { [store, weak self] in
            do {
                try await store.save(snapshot, revision: revision)
            } catch {
                self?.library.message = String(localized: "Vrste predvajanja ni bilo mogoče shraniti. Preveri prostor v napravi.")
            }
        }
    }
}
