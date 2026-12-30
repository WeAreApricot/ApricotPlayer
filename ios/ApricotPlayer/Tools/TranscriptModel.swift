import Foundation
import Observation

@MainActor
@Observable
final class TranscriptModel {
    private(set) var cues: [TranscriptCue] = []
    private(set) var matches: [TranscriptCue] = []
    private(set) var isLoading = true
    private(set) var currentCueID: Int?
    var errorMessage: String?
    var query = "" {
        didSet { if query != oldValue { filter() } }
    }

    func load(track: Track, localFile: URL?) async {
        // Returning from a pushed screen must not rebuild the list under VoiceOver.
        guard isLoading else { return }
        defer { isLoading = false }
        do {
            show(try await TranscriptStore().load(trackID: track.id, localFile: localFile) ?? [])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Reads the transcript again after it was made or changed elsewhere.
    func reload(track: Track) async {
        if let cues = try? await TranscriptStore().load(trackID: track.id, localFile: nil), cues != self.cues { show(cues) }
    }

    func importFile(_ url: URL, track: Track) async {
        do {
            show(try await TranscriptStore().importFile(url, trackID: track.id))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updatePosition(_ seconds: Double?) {
        let id = seconds.flatMap { TranscriptParser.activeCue(at: $0, in: cues)?.id }
        if id != currentCueID { currentCueID = id }
    }

    func remove(track: Track) {
        do {
            try TranscriptStore().remove(trackID: track.id)
            show([])
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private func show(_ cues: [TranscriptCue]) {
        self.cues = cues
        filter()
    }

    private func filter() {
        matches = query.isEmpty ? cues : cues.filter { $0.text.localizedStandardContains(query) }
    }
}
