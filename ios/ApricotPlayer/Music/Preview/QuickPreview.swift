import AVFoundation
import Observation
import SwiftUI

/// Plays a random part of a recording with its own player. Previews never enter the queue, the
/// history or the positions, and they start only by a command.
@MainActor @Observable
final class QuickPreview {
    static let shared = QuickPreview()

    enum Phase { case idle, loading, playing }

    private(set) var phase = Phase.idle
    private(set) var trackID: Track.ID?

    @ObservationIgnored var isMuted = false
    @ObservationIgnored private var engine: AVPlayer?
    @ObservationIgnored private var player: Player?
    @ObservationIgnored private var hold: Player.PreviewHold?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private var run = 0
    /// In a preview of a whole list the player stays silent between the parts.
    @ObservationIgnored private var keepsHold = false
    @ObservationIgnored private var hasActivatedSession = false
    @ObservationIgnored private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let center = NotificationCenter.default
        _ = center.addObserver(forName: AVAudioSession.interruptionNotification, object: nil, queue: .main) { [weak self] note in
            let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
            guard type == AVAudioSession.InterruptionType.began.rawValue else { return }
            MainActor.assumeIsolated { self?.interrupted(resumesLater: true) }
        }
        _ = center.addObserver(forName: AVAudioSession.routeChangeNotification, object: nil, queue: .main) { [weak self] note in
            let reason = note.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
            guard reason == AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue else { return }
            MainActor.assumeIsolated { self?.interrupted(resumesLater: false) }
        }
    }

    /// A preview from AudioVault would count as a whole download there.
    static func supports(_ track: Track) -> Bool { track.kind != .iptv && (track.kind != .audioVault || track.url.isFileURL) }

    func toggle(_ track: Track, player: Player) {
        if trackID == track.id { stop() } else { play(track, player: player) }
    }

    func play(_ track: Track, player: Player, inList: Bool = false) {
        silence()
        if let old = self.player, old !== player { release() }
        self.player = player
        keepsHold = inList
        trackID = track.id
        phase = .loading
        let run = run
        task = Task {
            var hasFailed = false
            do {
                try await listen(to: track, player: player)
            } catch {
                hasFailed = !(error is CancellationError) && !Task.isCancelled
            }
            guard run == self.run else { return }
            silence()
            if !keepsHold { release() }
            if hasFailed { player.announce(String(localized: "Predogled ni na voljo")) }
        }
    }

    /// Ends the preview and gives the sound back to the player.
    func stop() {
        silence()
        release()
    }

    /// Ends the preview when the listener starts something else instead.
    func handOver() {
        silence()
        hold = nil
        hasActivatedSession = false
    }

    private func silence() {
        run += 1
        task?.cancel()
        task = nil
        engine?.pause()
        engine?.replaceCurrentItem(with: nil)
        engine = nil
        phase = .idle
        trackID = nil
    }

    private func release() {
        keepsHold = false
        guard let hold, let player else { return }
        self.hold = nil
        player.endPreviewHold(hold)
        if hasActivatedSession, !player.isPlaying { player.deactivateSession() }
        hasActivatedSession = false
    }

    /// A call or unplugged headphones stop both sounds.
    private func interrupted(resumesLater: Bool) {
        guard let hold, let player else {
            if phase == .loading { silence() }
            return
        }
        let wasPlaying = hold.wasPlaying && !player.isPlaying
        handOver()
        guard wasPlaying else { return }
        player.savePosition()
        if resumesLater { player.resumesAfterInterruption = true }
    }

    // MARK: Sound

    private func listen(to track: Track, player: Player) async throws {
        if track.needsPreparedFile {
            let file = try await LocalAudio.open(track, library: player.library) { [weak player] in
                await player?.announce(String(localized: "Datoteka se najprej prenese na iPhone."))
            }
            try await file.withAccess { try await listen(to: Player.asset(for: file), of: track, player: player) }
        } else {
            let url = try await address(of: track, library: player.library)
            if url.isFileURL {
                try await LocalFile(url: url).withAccess { try await listen(to: AVURLAsset(url: url), of: track, player: player) }
            } else {
                let asset = AVURLAsset(url: url)
                player.podcasts.mediaLogin(for: track, at: url)?.attach(to: asset)
                try await listen(to: asset, of: track, player: player)
            }
        }
    }

    private func listen(to asset: AVAsset, of track: Track, player: Player) async throws {
        try Task.checkCancellation()
        let item = AVPlayerItem(asset: asset)
        item.audioTimePitchAlgorithm = player.preferences.pitch.algorithm
        let engine = AVPlayer(playerItem: item)
        engine.isMuted = isMuted
        self.engine = engine
        try await waitUntilReady(item)

        // It sounds as the recording will when it is played.
        let rate = track.isLive ? 1 : player.preferences.rate
        let length = Double(PreviewSettings.seconds(in: defaults)) * rate
        var generator = SystemRandomNumberGenerator()
        let start = track.isLive ? 0 : PreviewSettings.start(duration: item.duration.seconds, length: length, using: &generator)
        if start > 0 {
            _ = await engine.seek(to: CMTime(seconds: start, preferredTimescale: 600))
        }
        try Task.checkCancellation()

        // Only a part that is ready silences the player, so a slow source never does.
        try takeSound(from: player)
        let origin = engine.currentTime().seconds
        engine.defaultRate = Float(rate)
        engine.play()
        phase = .playing
        let deadline = ContinuousClock.now + .seconds(length / rate + 15)
        while ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(50))
            if player.isPlaying {
                // The listener started the player, for example on the lock screen.
                hold = nil
                hasActivatedSession = false
                return
            }
            if item.status == .failed { throw item.error ?? CocoaError(.fileReadUnknown) }
            let position = engine.currentTime().seconds
            let isAtEnd = item.duration.isNumeric && position >= item.duration.seconds - 0.05
            if position - origin >= length || isAtEnd { return }
        }
    }

    private func takeSound(from player: Player) throws {
        guard hold == nil || player.isPlaying else { return }
        hold = player.holdForPreview()
        guard hold?.wasPlaying == false else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .default, policy: .longFormAudio)
        try session.setActive(true)
        hasActivatedSession = true
    }

    private func address(of track: Track, library: Library) async throws -> URL {
        let url = library.resolvedURL(for: track)
        return url.isFileURL ? url : try await StreamOpener.shared.address(of: track)
    }

    private func waitUntilReady(_ item: AVPlayerItem) async throws {
        let deadline = ContinuousClock.now + .seconds(20)
        while item.status != .readyToPlay {
            if item.status == .failed { throw item.error ?? CocoaError(.fileReadUnknown) }
            guard ContinuousClock.now < deadline else { throw URLError(.timedOut) }
            try await Task.sleep(for: .milliseconds(30))
        }
    }
}
