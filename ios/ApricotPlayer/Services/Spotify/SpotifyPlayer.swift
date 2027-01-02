import Foundation

/// Controls the Spotify app on this iPhone or on another device of the user.
@MainActor @Observable
final class SpotifyPlayer {
    static let shared = SpotifyPlayer(api: .shared)

    enum Command: Equatable {
        case resume, pause, next, previous
        case seek(Double)
        case shuffle(Bool)
        case repeats(SpotifyPlayback.Repeat)
    }

    private(set) var playback: SpotifyPlayback?
    private(set) var devices: [SpotifyDevice] = []
    private(set) var problem: ServiceError?
    private(set) var isLoaded = false

    @ObservationIgnored private let api: SpotifyAPI?
    /// What waits for a device to play on.
    @ObservationIgnored private var waiting: (request: SpotifyRequest?, since: Date)?
    /// Until then the shown state is what the user just did, not an answer that is already on its way.
    @ObservationIgnored private var holdUntil = ContinuousClock.now
    @ObservationIgnored private var commands: Task<Bool, Never>?
    /// Changes when everything is forgotten, so a late answer does not bring it back.
    @ObservationIgnored private var run = 0

    init(api: SpotifyAPI?) { self.api = api }

    /// Follows Spotify while its screen is shown.
    func follow() async {
        await retryWaiting()
        while !Task.isCancelled {
            await refresh()
            // Spotify asks for a pause between questions. In between the position moves here.
            for _ in 0..<(problem == .busy ? 30 : 5) {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                if advance() { break }
            }
        }
    }

    func play(_ request: SpotifyRequest?, on device: String? = nil) async {
        guard let api else { return }
        let run = run
        problem = nil
        waiting = nil
        do {
            do {
                try await api.play(request, on: device)
            } catch ServiceError.spotifyDevice where device == nil {
                // With a single open Spotify there is nothing to ask.
                let found = try await api.devices()
                guard run == self.run else { return }
                devices = found
                guard found.count == 1, let only = found.first else { throw ServiceError.spotifyDevice }
                try await api.play(request, on: only.id)
            }
            await settle(expectsAnother: true)
        } catch {
            guard run == self.run else { return }
            if error as? ServiceError == .spotifyDevice { waiting = (request, .now) }
            report(error)
        }
    }

    /// Plays on another device, or starts there what was waiting for one.
    func use(_ device: SpotifyDevice) async {
        if let waiting { return await play(waiting.request, on: device.id) }
        if await perform({ try await $0.move(to: device.id) }) { await settle(expectsAnother: false) }
    }

    /// One command at a time, so they run in the order they were given.
    func send(_ command: Command) async {
        expect(command)
        let previous = commands
        let task = Task {
            _ = await previous?.value
            return await perform { api in
                switch command {
                case .resume: try await api.play(nil, on: nil)
                case .pause: try await api.pause()
                case .next: try await api.next()
                case .previous: try await api.previous()
                case .seek(let seconds): try await api.seek(to: seconds)
                case .shuffle(let isOn): try await api.shuffle(isOn)
                case .repeats(let mode): try await api.repeats(mode)
                }
            }
        }
        commands = task
        let isDone = await task.value
        // The last command of a quick series shows the result.
        guard commands == task else { return }
        commands = nil
        if isDone { await settle(expectsAnother: command == .next || command == .previous) }
    }

    func loadDevices() async {
        guard let api, let found = try? await api.devices() else { return }
        devices = found
    }

    func clear() {
        run += 1
        playback = nil
        devices = []
        problem = nil
        waiting = nil
        isLoaded = false
    }

    private func retryWaiting() async {
        // The user went to open Spotify and came back.
        guard let waiting, waiting.since.timeIntervalSinceNow > -600 else { return self.waiting = nil }
        await play(waiting.request)
    }

    private func perform(_ work: (SpotifyAPI) async throws -> Void) async -> Bool {
        guard let api else { return false }
        let run = run
        problem = nil
        do {
            try await work(api)
            return run == self.run
        } catch {
            guard run == self.run else { return false }
            holdUntil = .now
            report(error)
            return false
        }
    }

    /// Spotify needs a moment before it tells the new state.
    private func settle(expectsAnother: Bool) async {
        let run = run, old = playback?.item
        for _ in 0..<(expectsAnother ? 3 : 1) {
            try? await Task.sleep(for: .milliseconds(700))
            guard run == self.run, commands == nil else { return }
            holdUntil = .now
            await refresh()
            if playback?.item != old { return }
        }
    }

    private func refresh() async {
        guard let api else { return }
        let run = run
        do {
            let answer = try await api.state()
            guard run == self.run else { return }
            isLoaded = true
            // What stopped a command stays shown until the next one.
            if problem == .offline || problem == .busy { problem = nil }
            guard ContinuousClock.now >= holdUntil || answer?.item != playback?.item else { return }
            if playback != answer { playback = answer }
        } catch {
            guard run == self.run else { return }
            isLoaded = true
            if !Task.isCancelled { report(error) }
        }
    }

    private func report(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        problem = error as? ServiceError ?? .offline
    }

    /// Moves the position by a second and tells whether the item has ended.
    private func advance() -> Bool {
        guard var playback, playback.isPlaying, playback.duration > 0 else { return false }
        playback.position = min(playback.position + 1, playback.duration)
        self.playback = playback
        return playback.position >= playback.duration
    }

    private func expect(_ command: Command) {
        guard var playback else { return }
        switch command {
        case .resume: playback.isPlaying = true
        case .pause: playback.isPlaying = false
        case .seek(let seconds): playback.position = max(0, min(seconds, playback.duration))
        case .shuffle(let isOn): playback.isShuffled = isOn
        case .repeats(let mode): playback.repeats = mode
        case .next, .previous: return
        }
        self.playback = playback
        holdUntil = .now + .seconds(2)
    }
}
