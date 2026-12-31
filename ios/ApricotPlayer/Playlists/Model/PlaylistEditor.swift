import Foundation
import SwiftUI

/// The entries of an open playlist. Every occurrence keeps its id through
/// edits, sorting and changes that come from elsewhere.
struct PlaylistEditor: Equatable, Sendable {
    private(set) var entries: [PlaylistEntry]
    /// Where the last edit sends VoiceOver.
    private(set) var focus: PlaylistFocus?
    private var undoSteps: [[PlaylistEntry]] = []

    private static let undoLimit = 20

    init(tracks: [Track]) {
        entries = tracks.map { PlaylistEntry(track: $0) }
    }

    var tracks: [Track] { entries.map(\.track) }
    var canUndo: Bool { !undoSteps.isEmpty }

    /// The entries whose title or author has `query`; all of them without one.
    func rows(matching query: String) -> [PlaylistRow] {
        let rows = entries.enumerated().map { PlaylistRow(index: $0.offset, entry: $0.element) }
        return query.isEmpty ? rows : rows.filter { $0.entry.track.matches(query) }
    }

    /// Takes over tracks that changed elsewhere. Occurrences that are still
    /// there keep their ids, also when the same track appears twice.
    mutating func reconcile(with tracks: [Track]) {
        guard tracks != self.tracks else { return }
        let changes = tracks.map(\.id).difference(from: entries.map(\.track.id)).inferringMoves()
        var ids: [UUID?] = entries.map(\.id)
        let old = ids
        for change in changes {
            switch change {
            case .remove(let offset, _, _): ids.remove(at: offset)
            case .insert(let offset, _, let origin): ids.insert(origin.flatMap { old[$0] }, at: offset)
            }
        }
        entries = zip(ids, tracks).map { PlaylistEntry(id: $0 ?? UUID(), track: $1) }
        // An older state would bring back what was changed elsewhere.
        undoSteps = []
        focus = nil
    }

    mutating func append(_ tracks: [Track]) {
        guard !tracks.isEmpty else { return }
        remember()
        let added = tracks.map { PlaylistEntry(track: $0) }
        entries += added
        focus = added.first.map { .entry($0.id) }
    }

    /// Removes the entries and goes to the next one that stays, else to the previous.
    mutating func remove(_ ids: Set<UUID>) {
        guard let first = entries.firstIndex(where: { ids.contains($0.id) }) else { return }
        remember()
        let next = entries[first...].first { !ids.contains($0.id) } ?? entries[..<first].last
        entries.removeAll { ids.contains($0.id) }
        focus = next.map { .entry($0.id) } ?? .empty
    }

    /// Moves one entry and returns its new index, or `nil` when it cannot move.
    @discardableResult
    mutating func move(_ id: UUID, _ move: PlaylistMove) -> Int? {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return nil }
        let destination = move.destination(from: index, count: entries.count)
        guard destination != index else { return nil }
        remember()
        entries.insert(entries.remove(at: index), at: destination)
        focus = .entry(id)
        return destination
    }

    /// Moves the selected entries together, in their present order. `up` and
    /// `down` place them one step before the first or after the last of them.
    mutating func move(_ ids: Set<UUID>, _ move: PlaylistMove) {
        let selected = entries.filter { ids.contains($0.id) }
        guard let first = entries.firstIndex(where: { ids.contains($0.id) }),
              let last = entries.lastIndex(where: { ids.contains($0.id) }) else { return }
        let rest = entries.filter { !ids.contains($0.id) }
        let target = switch move {
        case .up: max(first - 1, 0)
        case .down: min(last + 2 - selected.count, rest.count)
        case .top: 0
        case .bottom: rest.count
        }
        let result = Array(rest[..<target]) + selected + Array(rest[target...])
        guard result != entries else { return }
        remember()
        entries = result
        focus = selected.first.map { .entry($0.id) }
    }

    mutating func move(from source: IndexSet, to destination: Int) {
        var result = entries
        result.move(fromOffsets: source, toOffset: destination)
        guard result != entries else { return }
        remember()
        focus = source.first.map { .entry(entries[$0].id) }
        entries = result
    }

    mutating func sort(by order: TrackOrder) {
        arrange(order.sorted(entries, track: \.track))
    }

    mutating func reverse() {
        arrange(entries.reversed())
    }

    mutating func shuffle(using generator: inout some RandomNumberGenerator) {
        arrange(entries.shuffled(using: &generator))
    }

    mutating func undo() {
        guard let previous = undoSteps.popLast() else { return }
        entries = previous
        focus = nil
    }

    private mutating func arrange(_ result: [PlaylistEntry]) {
        guard result != entries else { return }
        remember()
        entries = result
        focus = nil
    }

    private mutating func remember() {
        undoSteps.append(entries)
        if undoSteps.count > Self.undoLimit { undoSteps.removeFirst() }
    }
}
