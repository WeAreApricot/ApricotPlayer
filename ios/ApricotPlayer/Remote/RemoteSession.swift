import CryptoKit
import Foundation
import Network

/// The computer this iPhone controls. The code is kept in the Keychain, so it is typed once.
@MainActor @Observable
final class RemoteSession {
    enum Phase: Equatable { case unpaired, searching, connected, unreachable, denied }

    static let shared = RemoteSession()

    private(set) var phase: Phase
    private(set) var computer = ""
    private(set) var playing: RemoteAnswer.Playing?

    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private var pairing: Pairing?
    @ObservationIgnored private var link: RemoteLink?
    /// The endpoint that answered last, tried first the next time.
    @ObservationIgnored private var known: NWEndpoint?
    /// Until then the shown state is what the user just did, not an answer that is already on its way.
    @ObservationIgnored private var holdUntil = ContinuousClock.now
    /// The run of `follow()` that may change this object. A newer run, a new code or disconnecting replaces it.
    @ObservationIgnored private var current = UUID()
    @ObservationIgnored private var pending: [DesktopCommand] = []
    @ObservationIgnored private var isSending = false

    private struct Pairing: Codable {
        var code: String
        var address: String
    }

    private static let secret = "pairing"

    init(secrets: any SecretStore = KeychainSecretStore(service: "ApricotPlayer.Remote")) {
        self.secrets = secrets
        pairing = (try? secrets.read(Self.secret)).flatMap { try? JSONDecoder().decode(Pairing.self, from: $0) }
        phase = pairing == nil ? .unpaired : .searching
    }

    /// `false` when the text is not a code or not an address.
    func pair(code: String, address: String) -> Bool {
        let address = address.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let code = RemoteCode(code), address.isEmpty || RemoteFinder.endpoint(address) != nil else { return false }
        current = UUID()
        known = nil
        pairing = Pairing(code: code.letters, address: address)
        phase = .searching
        return true
    }

    func disconnect() {
        current = UUID()
        try? secrets.remove(Self.secret)
        pairing = nil
        known = nil
        computer = ""
        playing = nil
        phase = .unpaired
        pending = []
    }

    /// Finds the computer and follows it until the screen closes.
    func follow() async {
        let run = UUID()
        current = run
        // A command from the last time this screen was open would surprise now.
        pending = []
        guard let pairing, let code = RemoteCode(pairing.code) else { return }
        guard let key = await Task.detached(operation: { code.key() }).value else { return }
        while isCurrent(run) {
            guard let found = await connect(key: key, address: pairing.address, run: run) else {
                if isCurrent(run), phase == .searching { phase = .unreachable }
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            if isCurrent(run) {
                link = found.link
                known = found.endpoint
                show(found.answer)
                // Only a code that worked is worth keeping.
                if let data = try? JSONEncoder().encode(pairing) { try? secrets.write(data, for: Self.secret) }
                async let sent: Void = sendPending()
                await poll(found.link, run: run)
                if link === found.link { link = nil }
                await found.link.close()
                await sent
            } else {
                await found.link.close()
            }
        }
    }

    private func isCurrent(_ run: UUID) -> Bool { run == current && !Task.isCancelled }

    /// One command at a time, so they run in the order they were given.
    func send(_ command: DesktopCommand) async {
        guard phase == .connected else { return }
        expect(command)
        pending = command.added(to: pending)
        await sendPending()
    }

    private func sendPending() async {
        guard !isSending else { return }
        isSending = true
        defer { isSending = false }
        while let link, !pending.isEmpty {
            let answer = await link.ask(pending.removeFirst())
            // When the computer did not run it, what it shows is right.
            if pending.isEmpty { holdUntil = answer?.accepted == true ? .now + .seconds(1) : .now }
        }
    }

    /// Shows the result at once. The player on the computer needs a moment.
    private func expect(_ command: DesktopCommand) {
        guard var playing else { return }
        switch command {
        case .play: playing.paused = false
        case .pause: playing.paused = true
        case .jump(let seconds): playing.position = Self.limited(playing.position + seconds, playing.duration)
        case .seek(let seconds): playing.position = Self.limited(seconds, playing.duration)
        case .status, .next, .previous: return
        }
        self.playing = playing
        holdUntil = .now + .milliseconds(1500)
    }

    private static func limited(_ position: Double, _ duration: Double?) -> Double {
        max(0, min(position, duration ?? .greatestFiniteMagnitude))
    }

    private func poll(_ link: RemoteLink, run: UUID) async {
        while isCurrent(run) {
            try? await Task.sleep(for: .seconds(1))
            guard isCurrent(run), let answer = await link.ask(.status), isCurrent(run) else { return }
            show(answer)
        }
    }

    private func show(_ answer: RemoteAnswer) {
        computer = answer.computer
        if phase != .connected { phase = .connected }
        guard !isSending && ContinuousClock.now >= holdUntil || answer.playing?.title != playing?.title else { return }
        if playing != answer.playing { playing = answer.playing }
    }

    private typealias Found = (link: RemoteLink, endpoint: NWEndpoint, answer: RemoteAnswer)

    /// The computer that opens a packet sealed with this code. Others on the network do not answer.
    private func connect(key: SymmetricKey, address: String, run: UUID) async -> Found? {
        let fixed = [known, RemoteFinder.endpoint(address)].compactMap(\.self)
        for endpoint in fixed {
            if let found = await reach(endpoint, key: key) { return found }
        }
        guard isCurrent(run) else { return nil }
        // After a short interruption the endpoint above answers again and the screen stays as it was.
        if phase == .connected {
            pending = []
            phase = .searching
        }
        var tried = Set(fixed)
        var isDenied = false
        for await finding in RemoteFinder.search(for: .seconds(12)) {
            guard isCurrent(run) else { return nil }
            switch finding {
            case .denied:
                isDenied = true
                phase = .denied
            case .computers(let endpoints):
                for endpoint in endpoints.subtracting(tried) {
                    tried.insert(endpoint)
                    if let found = await reach(endpoint, key: key) { return found }
                }
            }
        }
        // Access was allowed in the meantime.
        if isCurrent(run), !isDenied, phase == .denied { phase = .searching }
        return nil
    }

    private func reach(_ endpoint: NWEndpoint, key: SymmetricKey) async -> Found? {
        let link = RemoteLink(to: endpoint, key: key)
        await link.start()
        if let answer = await link.ask(.status) { return (link, endpoint, answer) }
        await link.close()
        return nil
    }
}
