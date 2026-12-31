import Foundation

/// Ordered queue whose displayed order is always the playing order.
struct PlaybackQueue: Equatable, Codable, Sendable {
    private(set) var entries: [QueueEntry] = []
    private(set) var currentID: UUID?

    var currentIndex: Int? {
        guard let currentID else { return nil }
        return entries.firstIndex { $0.id == currentID }
    }

    var currentEntry: QueueEntry? { currentIndex.map { entries[$0] } }

    var hasUpcoming: Bool {
        guard let currentIndex else { return !entries.isEmpty }
        return currentIndex + 1 < entries.count
    }

    func index(of id: UUID) -> Int? { entries.firstIndex { $0.id == id } }

    func nextID(wrapping: Bool) -> UUID? {
        guard let currentIndex else { return entries.first?.id }
        if currentIndex + 1 < entries.count { return entries[currentIndex + 1].id }
        return wrapping ? entries.first?.id : nil
    }

    func previousID(wrapping: Bool) -> UUID? {
        guard let currentIndex else { return nil }
        if currentIndex > 0 { return entries[currentIndex - 1].id }
        return wrapping ? entries.last?.id : nil
    }

    mutating func renameLocal(_ track: Track, title: String) {
        guard track.kind == .file, !title.isEmpty else { return }
        for index in entries.indices where entries[index].track.id == track.id && entries[index].track.kind == .file {
            let entry = entries[index]
            var copy = entry.track
            copy.title = title
            entries[index] = QueueEntry(id: entry.id, track: copy, isManual: entry.isManual)
        }
    }

    mutating func select(_ id: UUID) {
        guard index(of: id) != nil else { return }
        currentID = id
    }

    /// Replaces the queue, keeping manually added entries that have not played yet directly after the new current entry.
    mutating func replace(with tracks: [Track], startingAt start: Int) {
        guard !tracks.isEmpty else { return }
        let firstUpcoming = currentIndex.map { $0 + 1 } ?? 0
        let kept = entries.dropFirst(firstUpcoming).filter(\.isManual)
        let position = min(max(start, 0), tracks.count - 1)
        entries = tracks.map { QueueEntry(track: $0) }
        currentID = entries[position].id
        entries.insert(contentsOf: kept, at: position + 1)
    }

    /// Adds an entry after the current one or at the end. The first entry of an empty queue becomes current.
    mutating func add(_ track: Track, next: Bool) {
        let entry = QueueEntry(track: track, isManual: true)
        if next, let currentIndex {
            entries.insert(entry, at: currentIndex + 1)
        } else {
            entries.append(entry)
        }
        if currentID == nil { currentID = entry.id }
    }

    /// Uses the same offset meaning as `List.onMove`.
    mutating func move(fromOffsets source: IndexSet, toOffset destination: Int) {
        let moved = source.map { entries[$0] }
        let insertion = destination - source.count { $0 < destination }
        for index in source.reversed() { entries.remove(at: index) }
        entries.insert(contentsOf: moved, at: insertion)
    }

    /// Moves an entry by one position and returns its new index, or `nil` when it cannot move.
    mutating func shift(_ id: UUID, by offset: Int) -> Int? {
        guard let from = index(of: id), entries.indices.contains(from + offset) else { return nil }
        let entry = entries.remove(at: from)
        entries.insert(entry, at: from + offset)
        return from + offset
    }

    /// Moves an existing entry directly after the current one and returns its new index.
    mutating func moveNext(_ id: UUID) -> Int? {
        guard id != currentID, currentID != nil, let from = index(of: id) else { return nil }
        let entry = entries.remove(at: from)
        guard let currentIndex else { return nil }
        entries.insert(entry, at: currentIndex + 1)
        return currentIndex + 1
    }

    /// Removes entries. When the current one goes, the following survivor becomes current, then the preceding one.
    mutating func remove(_ ids: Set<UUID>) {
        if let currentIndex, ids.contains(entries[currentIndex].id) {
            let survivor = entries[currentIndex...].first { !ids.contains($0.id) }
                ?? entries[..<currentIndex].last { !ids.contains($0.id) }
            currentID = survivor?.id
        }
        entries.removeAll { ids.contains($0.id) }
    }

    mutating func removeUpcoming() {
        guard let currentIndex else { return }
        entries.removeSubrange((currentIndex + 1)...)
    }

    mutating func shuffleUpcoming(using generator: inout some RandomNumberGenerator) {
        guard let currentIndex else { return }
        let start = currentIndex + 1
        entries[start...].shuffle(using: &generator)
    }

    /// The part that may be written to disk. IPTV entries hold a harmless reference to their source.
    /// A raw IPTV address or an address with credentials stays in memory only.
    var persistable: PlaybackQueue {
        let removed = entries.filter { entry in
            let url = entry.track.url
            let isRawChannel = entry.track.kind == .iptv && url.scheme != BroadcastReference.scheme
            return isRawChannel || url.user() != nil || url.password() != nil
        }
        var copy = self
        copy.remove(Set(removed.map(\.id)))
        return copy
    }
}
