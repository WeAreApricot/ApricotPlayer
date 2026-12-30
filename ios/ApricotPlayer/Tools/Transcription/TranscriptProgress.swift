import Foundation

/// Says how far an unfinished transcript reaches, so it can continue after a stop or a relaunch.
struct TranscriptProgress: Codable, Equatable, Sendable {
    var language: String
    var position: Double
}

extension TranscriptStore {
    func save(_ cues: [TranscriptCue], trackID: String, progress: TranscriptProgress?) throws {
        guard !cues.isEmpty else { return }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try Data(TranscriptFormat.vtt.text(of: cues).utf8).write(to: file(for: trackID), options: .atomic)
        if let progress {
            try JSONEncoder().encode(progress).write(to: progressFile(for: trackID), options: .atomic)
        } else {
            removeProgress(trackID: trackID)
        }
    }

    func progress(trackID: String) -> TranscriptProgress? {
        guard let data = try? Data(contentsOf: progressFile(for: trackID)) else { return nil }
        return try? JSONDecoder().decode(TranscriptProgress.self, from: data)
    }

    func removeProgress(trackID: String) {
        try? FileManager.default.removeItem(at: progressFile(for: trackID))
    }

    private func progressFile(for trackID: String) -> URL {
        file(for: trackID).deletingPathExtension().appendingPathExtension("progress")
    }
}
