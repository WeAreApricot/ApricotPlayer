import Foundation

/// Reads the beginning of a stream. The system player follows redirects by
/// itself, so an address with a login is checked here before it gets it.
struct StreamProbe: Sendable {
    private static let mediaLimit = 8192

    /// Replace the network in tests.
    var protocols: @Sendable () -> [AnyClass] = { [] }

    /// Throws `StreamError.insecureRedirect` when the rule stops the way, and
    /// `StreamError.connection` when there is no answer in time.
    func look(at request: StreamRequest, timeout: Double, limit: Int = 1024) async throws -> StreamAnswer {
        guard request.rule.permits(request.url) else { throw StreamError.insecure }
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpCookieStorage = nil
        configuration.urlCache = nil
        configuration.timeoutIntervalForResource = timeout
        let classes = protocols()
        if !classes.isEmpty { configuration.protocolClasses = classes }
        let session = URLSession(configuration: configuration)
        defer { session.invalidateAndCancel() }
        let guardian = RedirectGuard(rule: request.rule)
        var ask = BroadcastHTTP.request(request.url, timeout: timeout)
        if let agent = request.userAgent { ask.setValue(agent, forHTTPHeaderField: "User-Agent") }
        if let cookie = request.cookie { ask.setValue(cookie, forHTTPHeaderField: "Cookie") }
        do {
            let (bytes, response) = try await session.bytes(for: ask, delegate: guardian)
            if guardian.hasRefused { throw StreamError.insecureRedirect }
            guard let http = response as? HTTPURLResponse else { throw StreamError.connection }
            let contentType = http.value(forHTTPHeaderField: "Content-Type") ?? ""
            var head = Data()
            do {
                for try await byte in bytes {
                    head.append(byte)
                    if head.count >= limit { break }
                    // A long list is read whole, but not the media itself.
                    if head.count == Self.mediaLimit, StreamFormat(contentType: contentType, head: head) != .hls { break }
                }
            } catch {
                // A slow stream still answered; what came is enough to decide.
                try Task.checkCancellation()
            }
            return StreamAnswer(
                url: http.url ?? request.url, status: http.statusCode,
                contentType: contentType, head: head)
        } catch let error as StreamError {
            throw error
        } catch {
            try Task.checkCancellation()
            throw guardian.hasRefused ? StreamError.insecureRedirect : StreamError.connection
        }
    }
}
