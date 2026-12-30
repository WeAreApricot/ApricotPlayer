import Foundation

/// Edits of the playlist collection. Names are unique, because the desktop
/// player recognises a synced playlist by its name.
extension [Playlist] {
    subscript(playlist id: Playlist.ID) -> Playlist? {
        first { $0.id == id }
    }

    /// The name as it is saved.
    func validName(_ name: String, except id: Playlist.ID? = nil) throws(PlaylistNameError) -> String {
        let name = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !name.isEmpty else { throw .empty }
        guard !contains(where: { $0.id != id && Self.isSame($0.name, name) }) else { throw .taken }
        return name
    }

    /// `name`, with a number when another playlist already has it.
    func freeName(_ name: String) -> String {
        let trimmed = name.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        let base = trimmed.isEmpty ? String(localized: "Seznam") : trimmed
        var candidate = base
        var number = 2
        while contains(where: { Self.isSame($0.name, candidate) }) {
            candidate = "\(base) \(number)"
            number += 1
        }
        return candidate
    }

    @discardableResult
    mutating func create(named name: String, tracks: [Track] = []) throws(PlaylistNameError) -> Playlist {
        let playlist = Playlist(name: try validName(name), tracks: tracks)
        insert(playlist, at: 0)
        return playlist
    }

    mutating func rename(_ id: Playlist.ID, to name: String) throws(PlaylistNameError) {
        let name = try validName(name, except: id)
        guard let index = firstIndex(where: { $0.id == id }) else { return }
        self[index].name = name
    }

    @discardableResult
    mutating func duplicate(_ id: Playlist.ID) -> Playlist? {
        guard let index = firstIndex(where: { $0.id == id }) else { return nil }
        let copy = Playlist(name: freeName(self[index].name), tracks: self[index].tracks)
        insert(copy, at: index + 1)
        return copy
    }

    mutating func setTracks(_ tracks: [Track], of id: Playlist.ID) {
        guard let index = firstIndex(where: { $0.id == id }), self[index].tracks != tracks else { return }
        self[index].tracks = tracks
    }

    mutating func append(_ tracks: [Track], to id: Playlist.ID) {
        guard !tracks.isEmpty, let index = firstIndex(where: { $0.id == id }) else { return }
        self[index].tracks += tracks
    }

    /// Moves a playlist and returns its new index, or `nil` when it cannot move.
    @discardableResult
    mutating func move(_ id: Playlist.ID, _ move: PlaylistMove) -> Int? {
        guard let index = firstIndex(where: { $0.id == id }) else { return nil }
        let destination = move.destination(from: index, count: count)
        guard destination != index else { return nil }
        insert(remove(at: index), at: destination)
        return destination
    }

    private static func isSame(_ left: String, _ right: String) -> Bool {
        left.compare(right, options: .caseInsensitive) == .orderedSame
    }
}
