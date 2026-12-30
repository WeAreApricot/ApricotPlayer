import Foundation
import Observation
import SwiftUI

/// The remembered order of one open list and the facts it needs. The facts change only after
/// a command, so rows never move while VoiceOver reads them.
@MainActor @Observable
final class ListSorting {
    private(set) var order: ListOrder
    /// How many of the files are measured, while measuring runs.
    private(set) var progress: (done: Int, total: Int)?
    private(set) var pending: [TempoSource] = []
    private(set) var moved: MovedRow?
    private(set) var tempos: [Track.ID: SongTempo] = [:]
    /// The list itself needs tempos, for example a smart list with a tempo rule.
    var needsTempo = false

    private var added: [Track.ID: Date] = [:]
    @ObservationIgnored private var tracks: [Track] = []
    @ObservationIgnored private var measured: [Track] = []
    @ObservationIgnored private var library: Library?
    @ObservationIgnored private var downloads: Downloads?
    @ObservationIgnored private var task: Task<Void, Never>?
    @ObservationIgnored private let key: String
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let store: TempoStore

    init(list: String, defaults: UserDefaults = .standard, store: TempoStore? = nil) {
        key = "listOrder.\(list)"
        self.defaults = defaults
        self.store = store ?? .shared
        order = defaults.string(forKey: key).flatMap(ListOrder.init) ?? .original
    }

    isolated deinit { task?.cancel() }

    var usesTempo: Bool { order.isByTempo || needsTempo }
    var isOriginal: Bool { order == .original }

    /// Rows at the end of a list sorted by tempo.
    var unknownCount: Int { tracks.count { tempos[$0.id] == nil } }

    var hasFolderFiles: Bool { pending.contains { $0.file == nil } }

    func sorted<Item>(_ items: [Item], track: (Item) -> Track) -> [Item] {
        order.sorted(items, tempos: tempos, added: added, track: track)
    }

    /// Takes the facts for the tracks in the list. `measured` are all tracks whose tempo matters.
    func refresh(_ tracks: [Track], measuring measured: [Track]? = nil, library: Library, downloads: Downloads) {
        self.tracks = tracks
        self.measured = measured ?? tracks
        self.library = library
        self.downloads = downloads
        reload()
    }

    /// The menu says the new order itself. Only measuring needs a later announcement.
    func select(_ order: ListOrder, finished: @escaping () -> Void = {}) {
        guard order != self.order else { return }
        self.order = order
        defaults.set(order == .original ? nil : order.rawValue, forKey: key)
        if !usesTempo { stop() }
        reload()
        // Files in chosen folders may have to be downloaded, so those wait for the button.
        if order.isByTempo, !pending.isEmpty, !hasFolderFiles { measure(finished: finished) }
    }

    func measure(finished: @escaping () -> Void = {}) {
        let sources = pending
        guard task == nil, !sources.isEmpty, let library else { return }
        progress = (0, sources.count)
        task = Task { [weak self, store] in
            await store.measure(sources) { self?.progress = ($0, sources.count) } open: { try await LocalAudio.open($0, library: library) }
            guard let self, !Task.isCancelled else { return }
            task = nil
            progress = nil
            reload()
            finished()
        }
    }

    func cancelMeasuring() {
        stop()
        // What is already measured counts.
        reload()
        announce(String(localized: "Merjenje je prekinjeno"))
    }

    func announceOrder() {
        announce(unknownCount == 0
            ? String(localized: "Razvrščeno: \(order.name)")
            : String(localized: "Razvrščeno: \(order.name). Brez znanega tempa, na koncu: \(unknownCount)"))
    }

    /// Texts and commands for a row, or `nil` when the list is not sorted by tempo.
    func rowTempo(_ track: Track, row: some Hashable) -> TrackRowTempo? {
        guard order.isByTempo else { return nil }
        let id = AnyHashable(row)
        return TrackRowTempo(
            text: tempos[track.id]?.text,
            correct: { [weak self] in self?.correct(track, row: id) },
            reload: { [weak self] in self?.takeChange(of: track, row: id) }
        )
    }

    private func correct(_ track: Track, row: AnyHashable) {
        guard let bpm = store.correct(track.id) else {
            announce(String(localized: "Drug tempo ni znan"))
            return
        }
        tempos[track.id] = SongTempo(bpm: bpm)
        follow(row)
        let place = (sorted(tracks, track: \.self).firstIndex { $0.id == track.id } ?? 0) + 1
        announce(String(localized: "Nov tempo: \(Int(bpm.rounded())) BPM, mesto \(place) od \(tracks.count)"))
    }

    private func takeChange(of track: Track, row: AnyHashable) {
        let tempo = store.tempo(for: track.id)
        guard tempo != tempos[track.id] else { return }
        tempos[track.id] = tempo
        follow(row)
    }

    private func follow(_ row: AnyHashable) {
        moved = MovedRow(id: row, number: (moved?.number ?? 0) + 1)
    }

    private func stop() {
        task?.cancel()
        task = nil
        progress = nil
    }

    private func reload() {
        guard let library, let downloads else { return }
        if usesTempo {
            tempos = Dictionary(tracks.compactMap { track in store.tempo(for: track.id).map { (track.id, $0) } }, uniquingKeysWith: { first, _ in first })
            var seen = Set<Track.ID>()
            pending = measured.compactMap { track in
                guard seen.insert(track.id).inserted, let source = TempoSource(track, library: library) else { return nil }
                return store.needsMeasuring(source) ? source : nil
            }
        } else {
            tempos = [:]
            pending = []
        }
        added = order.isByDate ? AddedDates.read(tracks, library: library, downloads: downloads) : [:]
    }

    private func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
