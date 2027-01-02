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
    /// Another item was asked for and is not known yet.
    private(set) var isChanging = false

    @ObservationIgnored private let api: SpotifyAPI?
    /// What waits for a device to play on.
    @ObservationIgnored private var waiting: (request: SpotifyRequest?, since: Date)?
    /// The last thing the user asked for. Each waits for the one before, so they reach Spotify in order.
    @ObservationIgnored private var last: Task<Bool, Never>?
    /// Counts what the user asked for. A state from before the newest is not shown, because it does not know of it yet.
    @ObservationIgnored private var asked = 0
    /// Spotify needs a moment before it tells the new state.
    @ObservationIgnored private var holdUntil = ContinuousClock.now
    /// Only the answer to the newest question counts.
    @ObservationIgnored private var questions = 0
    /// Spotify asked for a pause, which the questions for the state respect.
    @ObservationIgnored private var quietUntil = ContinuousClock.now
    /// Changes when everything is forgotten, so a late answer does not bring it back.
    @ObservationIgnored private var run = 0

    init(api: SpotifyAPI?) {
        self.api = api
        api?.account.ended = { [weak self] in self?.clear() }
    }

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

    func play(_ request: SpotifyRequest) async {
        waiting = nil
        await perform(expectsAnother: true) { try await self.start(request, on: nil, $0) }
    }

    /// Plays on another device, or starts there what is waiting for one.
    func use(_ device: SpotifyDevice) async {
        await perform(expectsAnother: true) { api in
            // Something can begin to wait only when its own turn comes, so this is decided here.
            if let waiting = self.waiting {
                try await self.start(waiting.request, on: device.id, api)
            } else {
                try await api.move(to: device.id)
            }
        }
    }

    func send(_ command: Command) async {
        var command = command
        if case .seek(let seconds) = command {
            // The position belongs to the item before.
            guard !isChanging else { return }
            let end = playback?.duration ?? 0
            command = .seek(max(0, end > 0 ? min(seconds, end) : seconds))
        }
        expect(command)
        await perform(expectsAnother: command == .next || command == .previous) { [command] api in
            switch command {
            case .resume: try await self.start(nil, on: nil, api)
            case .pause: try await api.pause()
            case .next: try await api.next()
            case .previous: try await api.previous()
            case .seek(let seconds): try await api.seek(to: seconds)
            case .shuffle(let isOn): try await api.shuffle(isOn)
            case .repeats(let mode): try await api.repeats(mode)
            }
        }
    }

    func loadDevices() async {
        guard let api else { return }
        do { devices = try await api.devices() } catch { respectPause(error) }
    }

    /// The next account must not see or continue anything of this one.
    private func clear() {
        run += 1
        last = nil
        isChanging = false
        playback = nil
        devices = []
        problem = nil
        waiting = nil
        isLoaded = false
    }

    private func retryWaiting() async {
        // The user went to open Spotify and came back.
        guard let waiting, waiting.since.timeIntervalSinceNow > -600 else { return self.waiting = nil }
        await perform(expectsAnother: true) { try await self.start(waiting.request, on: nil, $0) }
    }

    private func start(_ request: SpotifyRequest?, on device: String?, _ api: SpotifyAPI) async throws {
        let run = run, before = waiting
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
        } catch let error as ServiceError {
            guard run == self.run else { throw error }
            switch error {
            case .spotifyDevice, .spotifyChoice: waiting = (request, .now)
            // The choice can be repeated, and still means the same.
            case .offline, .busy: waiting = before
            default: break
            }
            throw error
        }
    }

    /// Does one thing at a time and then shows the result, unless something newer was asked for.
    private func perform(expectsAnother: Bool, _ work: @escaping @MainActor (SpotifyAPI) async throws -> Void) async {
        guard let api else { return }
        let run = run, previous = last
        asked += 1
        let number = asked
        // A command right after another item was asked for also has to wait for that item.
        let wasChanging = isChanging, expectsAnother = expectsAnother || wasChanging
        isChanging = expectsAnother
        let task = Task {
            _ = await previous?.value
            // Signing out also forgets what has not started yet.
            guard run == self.run else { return false }
            problem = nil
            do {
                try await work(api)
                guard run == self.run else { return false }
                // It plays somewhere, so nothing waits for a device any more.
                waiting = nil
                return true
            } catch {
                if run == self.run { report(error) }
                return false
            }
        }
        last = task
        let isDone = await task.value
        guard run == self.run, number == asked else { return }
        last = nil
        // A failed command changed nothing, so the next answer corrects what is shown.
        if isDone || wasChanging {
            holdUntil = .now + .seconds(2)
            await settle(expectsAnother: expectsAnother)
        }
        if run == self.run, number == asked { isChanging = false }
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
        questions += 1
        let run = run, number = asked, question = questions
        do {
            let answer = try await api.state()
            guard run == self.run, number == asked, question == questions else { return }
            isLoaded = true
            // What stopped a command stays shown until the next one.
            if [.offline, .busy, .quota].contains(problem) { problem = nil }
            if playback != answer { playback = answer }
        } catch {
            guard run == self.run, number == asked, question == questions else { return }
            isLoaded = true
            if !Task.isCancelled { report(error) }
        }
    }

    private func report(_ error: any Error) {
        guard !(error is CancellationError) else { return }
        problem = error as? ServiceError ?? .offline
        respectPause(error)
    }

    private func respectPause(_ error: any Error) {
        guard let api, [.busy, .quota].contains(error as? ServiceError) else { return }
        quietUntil = api.account.pausedUntil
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
