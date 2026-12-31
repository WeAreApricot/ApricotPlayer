import AVFoundation

/// Opening of remote media. `StreamOpener` decides about the address; this only
/// follows its answer for the current item.
extension Player {
    func openStream(_ track: Track) {
        if !IPTVResolver.needsPreparation(track), let request = try? StreamRequest(track), let ready = try? streams.ready(request) {
            open(ready, of: track)
            return
        }
        prepareStream {
            // Some portals issue a fresh address for every playback.
            if IPTVResolver.needsPreparation(track) { try await IPTVResolver.prepare(track) }
            return try await self.streams.prepare(StreamRequest(track))
        }
    }

    /// Looks once for the reason or another address when a stream does not open.
    /// Returns `false` when the ordinary handling of the error should follow.
    func recoverStream(after error: (any Error)?) -> Bool {
        guard phase == .loading, liveRetries == 0, let stream, !isStreamChecked else { return false }
        isStreamChecked = true
        itemObservations.removeAll()
        prepareStream { [streams] in
            guard let next = try await streams.recover(stream) else { throw error ?? StreamError.connection }
            return next
        }
        return true
    }

    /// The stream plays, so its connection is worth remembering.
    func streamOpened() {
        if let stream { streams.plays(stream) }
        if let current { RecentChannels.shared.played(current, keepsHistory: library.keepsHistory) }
    }

    func songChanged(to title: String?) {
        guard let title, let current, SongHistory.isStation(current) else { return }
        SongHistory.shared.heard(title, on: current, keepsHistory: library.keepsHistory)
        if RadioStore.shared.library.announcesSongs, isPlaying, !title.contains("://") { announce(title) }
    }

    private func prepareStream(_ work: @escaping @MainActor () async throws -> StreamRequest) {
        guard let track = current else { return }
        let generation = generation
        prepareTask = Task {
            do {
                let request = try await work()
                guard !Task.isCancelled, generation == self.generation else { return }
                open(request, of: track)
            } catch {
                guard !Task.isCancelled, generation == self.generation else { return }
                // The search has already looked for the reason.
                isStreamChecked = true
                switch error {
                case StreamError.connection: fail(URLError(.cannotConnectToHost))
                case is StreamError, is IPTVError, is RadioError: fail(text: error.localizedDescription)
                default: fail(error)
                }
            }
        }
    }

    private func open(_ request: StreamRequest, of track: Track) {
        stream = request
        openAsset(mediaAsset(for: track, at: request.url, request: request), isLocal: false)
        watch(request)
    }

    /// The system player reads later lists and parts by itself and tells about a request only after sending it.
    /// The first one that takes a login over HTTP ends playback, so no other follows.
    private func watch(_ request: StreamRequest) {
        // Another address of the same recording opens without a new generation.
        watchTask?.cancel()
        guard streams.needsGuard(request), let item = engine.currentItem else { return }
        let generation = generation
        watchTask = Task {
            do {
                for try await event in item.allMetrics() {
                    guard !Task.isCancelled, generation == self.generation else { return }
                    guard event.requestedAddresses.contains(where: { !$0.isSecure && $0.carriesLogin }) else { continue }
                    fail(text: StreamError.insecureRedirect.localizedDescription)
                    engine.replaceCurrentItem(with: nil)
                    return
                }
            } catch {
                // Without a report there is nothing to judge; the lists were checked before opening.
            }
        }
    }
}

extension StreamRequest {
    /// The parts of a request that the system player accepts.
    var assetOptions: [String: Any] {
        var options: [String: Any] = [:]
        if let userAgent { options[AVURLAssetHTTPUserAgentKey] = userAgent }
        if let cookie, let host = url.host() {
            options[AVURLAssetHTTPCookiesKey] = cookie.split(separator: ";").compactMap { part -> HTTPCookie? in
                let pair = part.split(separator: "=", maxSplits: 1).map { String($0).trimmed }
                guard pair.count == 2 else { return nil }
                var cookie: [HTTPCookiePropertyKey: Any] = [.name: pair[0], .value: pair[1], .domain: host, .path: "/"]
                if url.isSecure { cookie[.secure] = "TRUE" }
                return HTTPCookie(properties: cookie)
            }
        }
        return options
    }
}

private extension AVMetricEvent {
    /// The addresses of a list or a part, with every redirect on the way.
    var requestedAddresses: [URL] {
        let request = switch self {
        case let list as AVMetricHLSPlaylistRequestEvent: list.mediaResourceRequestEvent
        case let part as AVMetricHLSMediaSegmentRequestEvent: part.mediaResourceRequestEvent
        default: self as? AVMetricMediaResourceRequestEvent
        }
        guard let request else { return [] }
        return [request.url].compactMap(\.self) + (request.networkTransactionMetrics?.transactionMetrics.compactMap(\.request.url) ?? [])
    }
}
