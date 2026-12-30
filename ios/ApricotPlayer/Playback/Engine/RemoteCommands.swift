import MediaPlayer

/// Connects headphones, the lock screen and Control Center to the same commands as the app.
@MainActor
final class RemoteCommands {
    private(set) var isConnected = false
    private var hasTargets = false
    private var action: ((RemoteCommand) -> Void)?
    private var center: MPRemoteCommandCenter { .shared() }

    func connect(_ action: @escaping (RemoteCommand) -> Void) {
        self.action = action
        isConnected = true
        for command in [center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.stopCommand] {
            command.isEnabled = true
        }
        // Targets are added once. A second set would run every command twice.
        guard !hasTargets else { return }
        hasTargets = true
        add(center.playCommand) { _ in .play }
        add(center.pauseCommand) { _ in .pause }
        add(center.togglePlayPauseCommand) { _ in .toggle }
        add(center.stopCommand) { _ in .stop }
        add(center.nextTrackCommand) { _ in .next }
        add(center.previousTrackCommand) { _ in .previous }
        add(center.skipForwardCommand) { _ in .skipForward }
        add(center.skipBackwardCommand) { _ in .skipBack }
        add(center.changePlaybackPositionCommand) { event in
            (event as? MPChangePlaybackPositionCommandEvent).map { .seek($0.positionTime) }
        }
        add(center.changePlaybackRateCommand) { event in
            (event as? MPChangePlaybackRateCommandEvent).map { .rate(Double($0.playbackRate)) }
        }
        center.changePlaybackRateCommand.supportedPlaybackRates = [0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    }

    private func add(_ command: MPRemoteCommand, map: @escaping @Sendable (MPRemoteCommandEvent) -> RemoteCommand?) {
        // The system does not promise the main thread here.
        command.addTarget { @Sendable [weak self] event in
            guard let value = map(event) else { return .commandFailed }
            Task { @MainActor in self?.action?(value) }
            return .success
        }
    }

    func update(canSeek: Bool, canGoNext: Bool, canGoPrevious: Bool, prefersSkips: Bool, skipBack: Int, skipForward: Int) {
        guard isConnected else { return }
        // The lock screen has room for one pair, so only the chosen pair is enabled.
        let skips = canSeek && prefersSkips
        center.skipBackwardCommand.preferredIntervals = [NSNumber(value: skipBack)]
        center.skipForwardCommand.preferredIntervals = [NSNumber(value: skipForward)]
        center.skipBackwardCommand.isEnabled = skips
        center.skipForwardCommand.isEnabled = skips
        center.nextTrackCommand.isEnabled = !skips && canGoNext
        center.previousTrackCommand.isEnabled = !skips && canGoPrevious
        center.changePlaybackPositionCommand.isEnabled = canSeek
        center.changePlaybackRateCommand.isEnabled = canSeek
    }

    func disable() {
        isConnected = false
        for command in [
            center.playCommand, center.pauseCommand, center.togglePlayPauseCommand, center.stopCommand,
            center.nextTrackCommand, center.previousTrackCommand, center.skipForwardCommand, center.skipBackwardCommand,
            center.changePlaybackPositionCommand, center.changePlaybackRateCommand
        ] {
            command.isEnabled = false
        }
    }
}
