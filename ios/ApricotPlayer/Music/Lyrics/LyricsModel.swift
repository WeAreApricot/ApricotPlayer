import Foundation
import Observation

@MainActor @Observable
final class LyricsModel {
    private(set) var lyrics: Lyrics?
    private(set) var lines: [LyricsLine] = []
    private(set) var isLoading = true
    private(set) var currentID: Int?
    var errorMessage: String?

    @ObservationIgnored private let store: LyricsStore

    init(store: LyricsStore = LyricsStore()) {
        self.store = store
    }

    var isTimed: Bool { lines.first?.seconds != nil }
    var canRemove: Bool { lyrics?.source == .imported || lyrics?.source == .online }

    func load(trackID: Track.ID, file: LocalFile?) async {
        // Returning from another screen must not rebuild the list under VoiceOver.
        guard isLoading else { return }
        show(await store.load(trackID: trackID, file: file))
        isLoading = false
    }

    func importFile(_ url: URL, trackID: Track.ID) async {
        do {
            show(try await store.importFile(url, trackID: trackID))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    /// Lyrics found online stay on the device, so they are not asked for again.
    func keep(_ found: Lyrics, trackID: Track.ID) {
        show(found)
        do {
            try store.save(found, trackID: trackID)
        } catch {
            errorMessage = String(localized: "Besedilo je prikazano, a ga ni mogoče shraniti. Preveri prostor na napravi.")
        }
    }

    /// Lyrics from the recording itself come back, if there are any.
    func remove(trackID: Track.ID, file: LocalFile?) async {
        do {
            try store.remove(trackID: trackID)
            show(await store.load(trackID: trackID, file: file))
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func updatePosition(_ seconds: Double?) {
        let id = seconds.flatMap { LyricsParser.current(at: $0, in: lines)?.id }
        if id != currentID { currentID = id }
    }

    private func show(_ lyrics: Lyrics?) {
        self.lyrics = lyrics
        lines = lyrics.map { LyricsParser.parse($0.text) } ?? []
        currentID = nil
    }
}
