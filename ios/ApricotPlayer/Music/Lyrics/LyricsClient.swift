import Foundation

/// Asks LRCLIB, the same source as the computer version.
struct LyricsClient: Sendable {
    private struct Answer: Decodable {
        var syncedLyrics: String?
        var plainLyrics: String?
        var instrumental: Bool?
    }

    var http = BroadcastHTTP.live

    func lyrics(for query: LyricsQuery) async throws -> Lyrics {
        guard let url = Self.address(for: query) else { throw LyricsError.notFound }
        let data: Data
        do {
            data = try await http.fetch(BroadcastHTTP.request(url, timeout: 20), 2_000_000, .fixed)
        } catch HTTPFailure.status(404) {
            throw LyricsError.notFound
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw LyricsError.unavailable
        }
        guard let answer = try? JSONDecoder().decode(Answer.self, from: data) else { throw LyricsError.unavailable }
        for text in [answer.syncedLyrics, answer.plainLyrics].compactMap({ $0 }) where !LyricsParser.parse(text).isEmpty {
            return Lyrics(text: text, source: .online)
        }
        throw answer.instrumental == true ? LyricsError.instrumental : LyricsError.notFound
    }

    static func address(for query: LyricsQuery) -> URL? {
        let title = query.title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !title.isEmpty, let base = URL(string: "https://lrclib.net/api/get") else { return nil }
        var items = [URLQueryItem(name: "track_name", value: title)]
        for (name, value) in [("artist_name", query.artist), ("album_name", query.album)] {
            let value = value.trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty { items.append(URLQueryItem(name: name, value: value)) }
        }
        if let duration = query.duration, duration.isFinite, (1..<86_400).contains(duration) {
            items.append(URLQueryItem(name: "duration", value: String(Int(duration))))
        }
        return BroadcastHTTP.address(base, query: items)
    }
}
