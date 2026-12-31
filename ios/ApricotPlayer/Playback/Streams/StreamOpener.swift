import Foundation

/// Finds the address the system player can open: HTTPS before HTTP for public
/// media, HLS instead of MPEG-TS for channels, and the stream behind a station
/// playlist. Answers are remembered, so only the first start waits.
struct StreamOpener: Sendable {
    static let shared = StreamOpener()

    /// Most servers without HTTPS refuse it at once; a few never answer.
    private static let secureLimit = 4.0
    private static let maximumLists = 12
    private static let listLimit = 262_144

    var memory = TransportMemory.shared
    var probe = StreamProbe()
    private let found = StreamCache()

    init(memory: TransportMemory = .shared, probe: StreamProbe = StreamProbe()) {
        self.memory = memory
        self.probe = probe
    }

    /// The address when it is known without asking the network.
    func ready(_ request: StreamRequest) throws -> StreamRequest? {
        var request = request
        try check(request)
        for _ in 0..<3 where needsSearch(request.url, isChannel: request.isChannel) {
            guard let address = found[request.url] else { return nil }
            if address == request.url { break }
            request.url = address
            try check(request)
        }
        if needsGuard(request) { return nil }
        guard triesSecure(request), let secure = request.url.secureVariant else { return request }
        switch memory.connection(to: request.url) {
        case .plain: return request
        case .secure: return upgraded(request, to: secure)
        case nil: return nil
        }
    }

    func prepare(_ request: StreamRequest) async throws -> StreamRequest {
        var request = request
        // A playlist may name another playlist, but not without end.
        for _ in 0..<3 where needsSearch(request.url, isChannel: request.isChannel) {
            try check(request)
            let address = try await search(request) ?? request.url
            found[request.url] = address
            if address == request.url { break }
            request.url = address
        }
        try check(request)
        if let ready = try ready(request) { return ready }
        if needsGuard(request) {
            let answer = try await probe.look(at: request, timeout: 12, limit: Self.listLimit)
            // A podcast with a key in the address may also ask for a login. The player has it.
            if answer.status == 401, request.rule == .open { return request.moved(to: answer.url) }
            try Self.check(answer)
            try await checkEntries(of: answer, for: request)
            // The player gets the end of the way, so nobody can redirect it again.
            return request.moved(to: answer.url)
        }
        if triesSecure(request), let secure = request.url.secureVariant, memory.connection(to: request.url) == nil {
            let candidate = upgraded(request, to: secure)
            do {
                let answer = try await probe.look(at: candidate, timeout: Self.secureLimit)
                // A private podcast asks for its login, which only HTTPS may carry.
                if answer.status == 401 || (answer.isGood && answer.format != .webPage) { return candidate }
            } catch {
                try Task.checkCancellation()
            }
        }
        return request
    }

    /// The address for a short part played outside the player.
    @MainActor
    func address(of track: Track) async throws -> URL {
        if IPTVResolver.needsPreparation(track) { try await IPTVResolver.prepare(track) }
        let request = try StreamRequest(track)
        if let ready = try ready(request) { return ready.url }
        return try await prepare(request).url
    }

    /// Call when the opened stream really plays.
    func plays(_ opened: StreamRequest) {
        guard triesSecure(opened) else { return }
        if let listed = opened.listed {
            memory.remember(.secure, for: listed)
        } else if !opened.url.isSecure {
            memory.remember(.plain, for: opened.url)
        }
    }

    /// Another address after the player could not open one, an explanation as
    /// an error, or `nil` when nothing better is known.
    func recover(_ opened: StreamRequest) async throws -> StreamRequest? {
        if let listed = opened.listed {
            memory.forget(listed)
            var plain = opened
            plain.url = listed
            plain.listed = nil
            return plain
        }
        if triesSecure(opened), memory.connection(to: opened.url) == .plain {
            memory.forget(opened.url)
            let next = try await prepare(opened)
            if next.url != opened.url { return next }
        }
        let answer: StreamAnswer
        do {
            answer = try await probe.look(at: opened, timeout: 8)
        } catch StreamError.connection {
            return nil
        }
        try Self.check(answer)
        if answer.format == .playlist {
            guard let entry = StationPlaylist.firstStream(in: answer.text) else { throw StreamError.emptyPlaylist }
            guard entry != opened.url else { return nil }
            var next = opened
            next.url = entry
            return try await prepare(next)
        }
        if let name = answer.format.unsupportedName { throw StreamError.unsupported(name) }
        return nil
    }

    // MARK: Rules

    private func check(_ request: StreamRequest) throws {
        guard request.url.isWebAddress else { throw StreamError.unsupported(request.url.scheme?.uppercased() ?? "") }
        guard request.rule.permits(request.url) else { throw StreamError.insecure }
    }

    private static func check(_ answer: StreamAnswer) throws {
        switch answer.status {
        case 200..<300: if answer.format == .webPage { throw StreamError.webPage }
        case 401, 403: throw StreamError.refused
        default: throw StreamError.status(answer.status)
        }
    }

    /// An HLS list sent over HTTPS may point to HTTP parts with the same login.
    /// Each quality and sound below it has a list of its own, which names the parts.
    private func checkEntries(of answer: StreamAnswer, for request: StreamRequest) async throws {
        guard answer.format == .hls else { return }
        try Self.checkParts(of: answer)
        let lists = HLSVariant.lists(in: answer.text, at: answer.url).filter(\.isSecure)
        try await withThrowingTaskGroup(of: Void.self) { group in
            for (index, url) in lists.prefix(Self.maximumLists).enumerated() {
                // Some providers refuse many connections at once.
                if index >= 3 { try await group.next() }
                let next = request.moved(to: url)
                group.addTask {
                    do {
                        try await Self.checkParts(of: probe.look(at: next, timeout: 6, limit: Self.listLimit))
                    } catch StreamError.connection {
                        // The player cannot use a list that does not answer either.
                    }
                }
            }
            try await group.waitForAll()
        }
    }

    private static func checkParts(of list: StreamAnswer) throws {
        for match in list.text.matches(of: /(?i)http:\/\/[^\s"]+/) {
            if let url = URL.web(String(match.output)), url.carriesLogin { throw StreamError.insecureRedirect }
        }
    }

    private func triesSecure(_ request: StreamRequest) -> Bool {
        request.rule == .open && !request.isChannel
    }

    /// Whether every address on the way must stay on HTTPS.
    func needsGuard(_ request: StreamRequest) -> Bool {
        guard request.url.isSecure else { return false }
        if case .login = request.rule { return true }
        return request.rule == .open && request.url.holdsCredentials
    }

    private func upgraded(_ request: StreamRequest, to secure: URL) -> StreamRequest {
        var next = request
        next.listed = request.url
        next.url = secure
        return next
    }

    // MARK: Search

    private func needsSearch(_ url: URL, isChannel: Bool) -> Bool {
        StationPlaylist.isPlaylist(url) || (isChannel && !HLSVariant.candidates(for: url).isEmpty)
    }

    /// `nil` when the address is already the best one.
    private func search(_ request: StreamRequest) async throws -> URL? {
        if StationPlaylist.isPlaylist(request.url) { return try await playlistEntry(request) }
        for candidate in HLSVariant.candidates(for: request.url) {
            var hls = request
            hls.url = candidate
            if let answer = try? await probe.look(at: hls, timeout: 8), answer.isGood, answer.format == .hls { return candidate }
            try Task.checkCancellation()
        }
        // Certain only after a look: some servers send something else from a .ts address.
        if let answer = try? await probe.look(at: request, timeout: 8), answer.isGood, let name = answer.format.unsupportedName {
            throw StreamError.unsupported(name)
        }
        try Task.checkCancellation()
        return nil
    }

    private func playlistEntry(_ request: StreamRequest) async throws -> URL? {
        let answer: StreamAnswer
        if triesSecure(request) {
            answer = try await memory.secureFirst(request.url) { url in
                var next = request
                next.url = url
                let answer = try await probe.look(at: next, timeout: Self.secureLimit * 2, limit: 65_536)
                try Self.check(answer)
                return answer
            }
        } else {
            answer = try await probe.look(at: request, timeout: 12, limit: 65_536)
            try Self.check(answer)
        }
        if answer.format == .hls { return nil }
        guard let entry = StationPlaylist.firstStream(in: answer.text) else { throw StreamError.emptyPlaylist }
        return entry
    }
}
