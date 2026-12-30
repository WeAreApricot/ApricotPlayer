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
    @ObservationIgnored private var generation = UUID()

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
        generation = UUID()
        known = nil
        pairing = Pairing(code: code.letters, address: address)
        phase = .searching
        return true
    }

    func disconnect() {
        generation = UUID()
        try? secrets.remove(Self.secret)
        pairing = nil
        known = nil
        computer = ""
        playing = nil
        phase = .unpaired
        close()
    }

    /// Finds the computer and follows it until the screen closes.
    func follow() async {
        let current = generation
        defer { if current == generation { close() } }
        guard let pairing, let code = RemoteCode(pairing.code) else { return }
        guard let key = await Task.detached(operation: { code.key() }).value else { return }
        while !Task.isCancelled, current == generation {
            if phase == .connected { phase = .searching }
            guard let found = await connect(key: key, address: pairing.address), current == generation, !Task.isCancelled else {
                if current == generation, !Task.isCancelled, phase == .searching { phase = .unreachable }
                try? await Task.sleep(for: .seconds(2))
                continue
            }
            link = found.link
            known = found.endpoint
            show(found.answer)
            // Only a code that worked is worth keeping.
            if let data = try? JSONEncoder().encode(pairing) { try? secrets.write(data, for: Self.secret) }
            await poll(found.link, generation: current)
            await found.link.close()
            if current == generation { link = nil }
        }
    }

    func send(_ command: DesktopCommand) async {
        guard phase == .connected, let link else { return }
        expect(command)
        guard let answer = await link.ask(command), !answer.accepted else { return }
        // The computer did not run it, so what it shows is right.
        holdUntil = .now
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

    private func poll(_ link: RemoteLink, generation current: UUID) async {
        while !Task.isCancelled, current == generation {
            try? await Task.sleep(for: .seconds(1))
            guard !Task.isCancelled, current == generation, let answer = await link.ask(.status) else { return }
            guard current == generation else { return }
            show(answer)
        }
    }

    private func show(_ answer: RemoteAnswer) {
        computer = answer.computer
        if phase != .connected { phase = .connected }
        guard ContinuousClock.now >= holdUntil || answer.playing?.title != playing?.title else { return }
        if playing != answer.playing { playing = answer.playing }
    }

    private typealias Found = (link: RemoteLink, endpoint: NWEndpoint, answer: RemoteAnswer)

    /// The computer that opens a packet sealed with this code. Others on the network do not answer.
    private func connect(key: SymmetricKey, address: String) async -> Found? {
        let fixed = [known, RemoteFinder.endpoint(address)].compactMap(\.self)
        for endpoint in fixed {
            if let found = await reach(endpoint, key: key) { return found }
        }
        var tried = Set(fixed)
        for await finding in RemoteFinder.search(for: .seconds(12)) {
            switch finding {
            case .denied:
                phase = .denied
            case .computers(let endpoints):
                if phase == .denied { phase = .searching }
                for endpoint in endpoints.subtracting(tried) {
                    tried.insert(endpoint)
                    if let found = await reach(endpoint, key: key) { return found }
                }
            }
        }
        return nil
    }

    private func reach(_ endpoint: NWEndpoint, key: SymmetricKey) async -> Found? {
        let link = RemoteLink(to: endpoint, key: key)
        await link.start()
        if let answer = await link.ask(.status) { return (link, endpoint, answer) }
        await link.close()
        return nil
    }

    private func close() {
        guard let link else { return }
        self.link = nil
        Task { await link.close() }
    }
}
