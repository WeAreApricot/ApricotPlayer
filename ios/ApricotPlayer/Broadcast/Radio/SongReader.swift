import Foundation

/// Asks a station once what it plays. Only up to the first song title is read.
struct SongReader: Sendable {
    /// The song of a station that is not playing.
    @MainActor
    func song(of track: Track) async throws -> String {
        let request = try StreamRequest(track)
        let opener = StreamOpener.shared
        if let ready = try opener.ready(request) { return try await song(at: ready) }
        return try await song(at: opener.prepare(request))
    }

    @concurrent
    func song(at stream: StreamRequest) async throws -> String {
        guard stream.rule.permits(stream.url) else { throw StreamError.insecure }
        var request = BroadcastHTTP.request(stream.url, timeout: 12)
        request.setValue("1", forHTTPHeaderField: "Icy-MetaData")
        let session = URLSession(configuration: .ephemeral)
        defer { session.invalidateAndCancel() }
        guard let (bytes, response) = try? await session.bytes(for: request, delegate: RedirectGuard(rule: stream.rule)) else {
            try Task.checkCancellation()
            throw RadioError.noSong
        }
        guard let http = response as? HTTPURLResponse, http.statusCode == 200,
            let interval = http.value(forHTTPHeaderField: "icy-metaint").flatMap({ Int($0.trimmed) }), (1...262_144).contains(interval)
        else { throw RadioError.noSong }
        var skipped = 0
        var blocks = 0
        var remaining: Int?
        var block: [UInt8] = []
        do {
            for try await byte in bytes {
                if skipped < interval {
                    skipped += 1
                } else if let left = remaining {
                    block.append(byte)
                    remaining = left - 1
                } else {
                    remaining = Int(byte) * 16
                }
                guard remaining == 0 else { continue }
                if let title = Self.title(in: block) { return title }
                blocks += 1
                if blocks == 3 { break }
                (skipped, remaining, block) = (0, nil, [])
            }
        } catch {
            try Task.checkCancellation()
        }
        throw RadioError.noSong
    }

    static func title(in block: [UInt8]) -> String? {
        let bytes = block.filter { $0 != 0 }
        guard let text = String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1),
            let start = text.range(of: "StreamTitle='"),
            let end = text.range(of: "';", range: start.upperBound..<text.endIndex)
        else { return nil }
        let title = String(text[start.upperBound..<end.lowerBound]).trimmed
        return title.isEmpty || title == "-" ? nil : title
    }
}
