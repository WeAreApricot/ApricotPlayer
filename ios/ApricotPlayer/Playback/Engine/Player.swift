import AVFoundation
import AVKit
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
    /// Chosen for each recording anew. Files with the audiobook extension start with it.
    var isAudiobookMode = false { didSet { if isAudiobookMode != oldValue { updateNowPlaying() } } }
    var audioOptions: [MediaOption] = []
    var subtitleOptions: [MediaOption] = []
    var selectedAudio: Int?
    var selectedSubtitle: Int?

    var sleepTimer = SleepTimer.off { didSet { if sleepTimer != oldValue { cancelScheduledStart() } } }
    var loop = LoopRange() { didSet { if loop != oldValue { cancelScheduledStart() } } }
    /// Position before the last jump, available for undo.
    var undoPosition: Double?
    /// Grows when something outside the player screen asks for it.
    var presentationRequests = 0

    var queue = PlaybackQueue() {
        didSet {
            guard queue != oldValue else { return }
            cancelScheduledStart()
            let track = queue.currentEntry?.track
            if queue.currentEntry?.id != oldValue.currentEntry?.id, case .endOfChapter = sleepTimer {
                setSleepTimer(.off)
            }
            if track?.id != current?.id { isAudiobookMode = track?.isAudiobook ?? false }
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
    var canGoNext: Bool { hasNextChapter || queue.nextID(wrapping: preferences.repeatMode == .all) != nil }
    var canGoPrevious: Bool { canSeek || queue.previousID(wrapping: preferences.repeatMode == .all) != nil }
    var effectiveRate: Double { isLive ? 1 : rate }

    // MARK: Engine internals

    let library: Library
    let sound: SoundSettings
    let quickPositions: QuickPositions
    var engine = AVPlayer()
    @ObservationIgnored var timeObserver: Any?
    @ObservationIgnored var podcasts = PodcastStore.shared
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
    @ObservationIgnored var restartsAfterSeek = false
    @ObservationIgnored var seekTarget: Double?
    @ObservationIgnored var pausedAt: Date?
    @ObservationIgnored var startedAt = Date.distantFuture
    @ObservationIgnored var externallyPausedAt: Date?
    @ObservationIgnored var resumesAfterInterruption = false
    @ObservationIgnored var lastJump: Date?
    @ObservationIgnored var lastSavedAt = 0.0
    @ObservationIgnored var liveRetries = 0
    /// The remote address of the opened item. It may hold a login and is never saved.
    @ObservationIgnored var stream: StreamRequest?
    @ObservationIgnored var isStreamChecked = false
    @ObservationIgnored var streams = StreamOpener.shared
    @ObservationIgnored var vault = VaultModel.shared
    @ObservationIgnored var retryTask: Task<Void, Never>?
    @ObservationIgnored var prepareTask: Task<Void, Never>?
    @ObservationIgnored var watchTask: Task<Void, Never>?
    @ObservationIgnored var detailsTask: Task<Void, Never>?
    @ObservationIgnored var sleepTask: Task<Void, Never>?
    @ObservationIgnored var silenceTask: Task<Void, Never>?
    @ObservationIgnored var processor: AudioProcessor?
    /// The next item, opened early.
    @ObservationIgnored var standby: StandbyItem?
    /// An entry that cannot be opened early. It is not tried again while the current item plays.
    @ObservationIgnored var rejectedEntry: UUID?
    /// The previous item during an overlap.
    @ObservationIgnored var outgoing: OutgoingItem?
    @ObservationIgnored var crossfadeTask: Task<Void, Never>?
    @ObservationIgnored var pauseFade: Task<Void, Never>?
    @ObservationIgnored var incomingGain: Float = 1
    @ObservationIgnored var pauseGain: Float = 1
    @ObservationIgnored var sleepGain: Float = 1
    /// Keeps Picture in Picture alive while the player screen is closed.
    @ObservationIgnored var pictureInPicture: AVPlayerViewController?
    /// The controller holds its delegate weakly.
    @ObservationIgnored var pictureInPictureDelegate: VideoCoordinator?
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
        quickPositions = QuickPositions(defaults: defaults)
        preferences = PlaybackPreferences.load(from: defaults)
        sound.onChange = { [weak self] in self?.soundChanged() }
        if let saved = store.load() { queue = saved }
        engine.audiovisualBackgroundPlaybackPolicy = .continuesIfPossible
        applyVolume()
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
