import Foundation

struct TranscriptMatch: Identifiable, Sendable {
    struct ID: Hashable, Sendable {
        let track: String
        let cue: Int
    }
    let track: Track
    let cue: TranscriptCue
    var id: ID { ID(track: track.id, cue: cue.id) }
}

extension TranscriptStore {
    /// Search only saved transcripts, one file at a time. Never fetch media or feeds.
    @concurrent
    func search(_ query: String, tracks: [Track], limit: Int = 100) async throws -> [TranscriptMatch] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty, limit > 0 else { return [] }
        let stored = Set((try? FileManager.default.contentsOfDirectory(atPath: directory.path(percentEncoded: false))) ?? [])
        guard !stored.isEmpty else { return [] }
        var seen = Set<String>()
        var hits = [TranscriptMatch]()
        for track in tracks where seen.insert(track.id).inserted {
            try Task.checkCancellation()
            guard stored.contains(file(for: track.id).lastPathComponent),
                  let cues = try? await load(trackID: track.id, localFile: nil) else { continue }
            for cue in cues {
                try Task.checkCancellation()
                if cue.text.localizedStandardContains(term) {
                    hits.append(TranscriptMatch(track: track, cue: cue))
                    if hits.count == limit { return hits }
                }
            }
        }
        return hits
    }
}
