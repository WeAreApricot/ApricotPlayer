import Foundation
import Observation
import WidgetKit

/// Connects the player and the library with the parts of iOS outside the app: intents, widgets and the share sheet.
/// It exists from the start of the process, so it also works when iOS starts the app without a window.
@MainActor @Observable
final class AppSession: PlaybackControlling {
    private(set) static var current: AppSession?

    let library: Library
    let player: Player
    /// A section an intent asked for. The screens take it once.
    var requestedSection: AppSection?

    @ObservationIgnored private let importer: SharedItemImporter?
    @ObservationIgnored private var published: ListeningState?
    @ObservationIgnored private var observers: [Task<Void, Never>] = []

    init(library: Library, player: Player, inbox: ShareInbox? = .current) {
        self.library = library
        self.player = player
        importer = inbox.map { SharedItemImporter(inbox: $0) }
    }

    /// Call once, when the app is created.
    static func start(library: Library, player: Player) -> AppSession {
        let session = AppSession(library: library, player: player)
        current = session
        PlaybackBridge.playback = session
        session.observe()
        return session
    }

    /// Call whenever the app comes to the front.
    func becameActive() {
        Task {
            await RestorePoint().recoverIfInterrupted(stores: PhoneStores(session: self))
            receiveSharedItems()
        }
        publishListening()
        Task {
            await PodcastStore.shared.load()
            ApricotShortcuts.updateAppShortcutParameters()
        }
    }

    // MARK: Share sheet

    private func receiveSharedItems() {
        guard let result = importer?.receive(into: library) else { return }
        if !result.toPlay.isEmpty { player.playAll(result.toPlay) }
        if let problem = result.problem {
            library.message = problem
        } else if result.added > 0, result.toPlay.isEmpty {
            // Coming to the front moves VoiceOver, which would cut an ordinary announcement off.
            Announcer.post(
                String(localized: "Dodano iz deljenja. Število posnetkov: \(result.added)"),
                short: String(localized: "Dodano, \(result.added)"), isUrgent: true
            )
        }
    }

    // MARK: Widgets

    private func observe() {
        let player = player
        observers = [
            Task { [weak self] in
                // The running time is left out, so an update is sent only when something changes for the listener.
                let changes = Observations {
                    [player.current?.id, player.current?.title, "\(player.isPlaying)", "\(player.phase)",
                     player.duration.map { "\($0)" }, "\(player.isLive)", "\(player.effectiveRate)", player.undoPosition.map { "\($0)" }]
                }
                for await _ in changes { self?.publishListening() }
            },
            Task {
                for await isFailed in Observations({ player.phase == .failed }) where isFailed {
                    ErrorLog.shared.record(.playback, player.engine.currentItem?.error ?? CocoaError(.featureUnsupported))
                }
            },
            Task {
                var known: Set<String>?
                let failures = Observations {
                    Downloads.shared.records.compactMap { record -> String? in
                        guard case .failed(let failure) = record.state else { return nil }
                        return "\(record.id)|\(failure.rawValue)"
                    }
                }
                for await list in failures {
                    for item in list where known?.contains(item) == false {
                        ErrorLog.shared.record(.download, code: String(item.split(separator: "|").last ?? ""))
                    }
                    known = Set(list)
                }
            },
        ]
    }

    /// Writes what the widgets show, and only when it differs from what they already have.
    func publishListening(bookmark: Double? = nil) {
        var state = ListeningState(
            title: player.current?.title, isPlaying: player.isPlaying && player.phase == .ready, isLive: player.isLive,
            elapsed: player.elapsed, duration: player.duration, rate: player.effectiveRate,
            countsAtRate: player.preferences.remainingAtRate, bookmark: bookmark
        )
        if state.title?.contains("://") == true { state.title = String(localized: "Posnetek brez naslova") }
        if bookmark == nil, let published, published.title == state.title { state.bookmark = published.bookmark }
        if var previous = published {
            previous.date = state.date
            if previous == state { return }
        }
        do {
            try state.save()
        } catch {
            ErrorLog.shared.record(.widget, error)
            return
        }
        published = state
        WidgetCenter.shared.reloadTimelines(ofKind: WidgetKind.listening)
        ControlCenter.shared.reloadControls(ofKind: WidgetKind.playbackControl)
        ControlCenter.shared.reloadControls(ofKind: WidgetKind.bookmarkControl)
    }

    // MARK: Commands of intents

    var isPlaying: Bool { player.isPlaying }

    func startListening() async throws {
        if player.current == nil {
            guard let last = library.last else { throw PlaybackIntentError.nothingToPlay }
            player.play(last)
        } else {
            player.resume()
        }
        try await waitForSound()
    }

    func play(_ tracks: [Track]) async throws {
        guard !tracks.isEmpty else { throw PlaybackIntentError.nothingToPlay }
        if tracks.count == 1 { player.play(tracks[0]) } else { player.playAll(tracks) }
        try await waitForSound()
    }

    func pauseListening() { player.pause() }

    func bookmarkPosition() throws -> Double {
        guard let current = player.current else { throw PlaybackIntentError.nothingToPlay }
        guard !player.isLive, !current.isLive else { throw PlaybackIntentError.cannotBookmark }
        let position = player.elapsed
        player.addBookmark()
        library.flush()
        publishListening(bookmark: position)
        return position
    }

    /// iOS may suspend a background start as soon as the intent ends, so it ends when sound plays.
    private func waitForSound() async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while player.isPlaying, player.phase != .ready, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(100))
        }
        guard !player.isPlaying, let text = player.errorText else { return }
        // The intent tells the reason, so the app must not show it again when it opens.
        if library.message == text { library.message = nil }
        throw PlaybackIntentError.failed(text)
    }
}
