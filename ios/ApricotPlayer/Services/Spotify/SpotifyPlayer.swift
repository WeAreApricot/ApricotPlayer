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
    /// The last thing the user asked for. Each waits for the one before, so they reach Spotify in order.
    @ObservationIgnored private var last: Task<Bool, Never>?
    /// Counts what the user asked for. A state from before the newest is not shown, because it does not know of it yet.
    @ObservationIgnored private var asked = 0
    /// Spotify needs a moment before it tells the new state.
    @ObservationIgnored private var holdUntil = ContinuousClock.now
    /// Spotify asked for a pause, which the questions for the state respect.
    @ObservationIgnored private var quietUntil = ContinuousClock.now
    /// Changes when everything is forgotten, so a late answer does not bring it back.
    @ObservationIgnored private var run = 0

    init(api: SpotifyAPI?) { self.api = api }

    /// Follows Spotify while its screen is shown.
    func follow() async {
        await retryWaiting()
        while !Task.isCancelled {
            await refresh()
            // Spotify asks for a pause between questions. In between the position moves here.
            for _ in 0..<5 {
                try? await Task.sleep(for: .seconds(1))
                if Task.isCancelled { return }
                if advance() { break }
            }
        }
    }

    func play(_ request: SpotifyRequest?, on device: String? = nil) async {
        waiting = nil
        if await perform({ try await self.start(request, on: device, $0) }) { await settle(expectsAnother: true) }
    }

    /// Plays on another device, or starts there what was waiting for one.
    func use(_ device: SpotifyDevice) async {
        if let waiting { return await play(waiting.request, on: device.id) }
        if await perform({ try await $0.move(to: device.id) }) { await settle(expectsAnother: false) }
    }

    func send(_ command: Command) async {
        var command = command
        if case .seek(let seconds) = command {
            let end = playback?.duration ?? 0
            command = .seek(max(0, end > 0 ? min(seconds, end) : seconds))
        }
        expect(command)
        let isDone = await perform { [command] api in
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
        if isDone { await settle(expectsAnother: command == .next || command == .previous) }
    }

    func loadDevices() async {
        guard let api, let found = try? await api.devices() else { return }
        devices = found
    }

    func clear() {
        run += 1
        last = nil
        quietUntil = .now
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

    private func start(_ request: SpotifyRequest?, on device: String?, _ api: SpotifyAPI) async throws {
        let run = run
        waiting = nil
        do {
            do {
                try await api.play(request, on: device)
            } catch ServiceError.spotifyDevice where device == nil {
                // With a single open Spotify there is nothing to ask.
                let found = try await api.devices()
                guard run == self.run else { return }
                devices = found
                guard found.count <= 1 else { throw ServiceError.spotifyChoice }
                guard let only = found.first else { throw ServiceError.spotifyDevice }
                try await api.play(request, on: only.id)
            }
        } catch let error as ServiceError where error == .spotifyDevice || error == .spotifyChoice {
            if run == self.run { waiting = (request, .now) }
            throw error
        }
    }

    /// Does one thing at a time. Tells whether it succeeded and nothing newer was asked for, so its result can be shown.
    private func perform(_ work: @escaping @MainActor (SpotifyAPI) async throws -> Void) async -> Bool {
        guard let api else { return false }
        let run = run, previous = last
        asked += 1
        let number = asked
        let task = Task {
            _ = await previous?.value
            // Signing out also forgets what has not started yet.
            guard run == self.run else { return false }
            problem = nil
            do {
                try await work(api)
                guard run == self.run else { return false }
                quietUntil = .now
                return true
            } catch {
                if run == self.run { report(error) }
                return false
            }
        }
        last = task
        let isDone = await task.value
        guard run == self.run, number == asked else { return false }
        last = nil
        // A failed command changed nothing, so the next answer corrects what is shown.
        if isDone { holdUntil = .now + .seconds(2) }
        return isDone
    }

    /// Shows the result of the newest command.
    private func settle(expectsAnother: Bool) async {
        let run = run, number = asked, old = playback?.item
        for _ in 0..<(expectsAnother ? 3 : 1) {
            try? await Task.sleep(for: .milliseconds(700))
            guard run == self.run, number == asked else { return }
            holdUntil = .now
            await refresh()
            if playback?.item != old { return }
        }
    }

    private func refresh() async {
        guard let api, last == nil, ContinuousClock.now >= max(holdUntil, quietUntil) else { return }
        let run = run, number = asked
        do {
            let answer = try await api.state()
            guard run == self.run, number == asked else { return }
            isLoaded = true
            // What stopped a command stays shown until the next one.
            if [.offline, .busy, .quota].contains(problem) { problem = nil }
            if playback != answer { playback = answer }
        } catch {
            guard run == self.run, number == asked else { return }
            isLoaded = true
            if !Task.isCancelled { report(error) }
        }
    }

    private func report(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        problem = error as? ServiceError ?? .offline
        if problem == .busy || problem == .quota, let api { quietUntil = api.account.pausedUntil }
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
        case .seek(let seconds): playback.position = seconds
        case .shuffle(let isOn): playback.isShuffled = isOn
        case .repeats(let mode): playback.repeats = mode
        case .next, .previous: return
        }
        self.playback = playback
    }
}
