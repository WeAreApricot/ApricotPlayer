import Foundation

struct FileAlbum: Identifiable, Hashable {
    /// Two albums may have the same name, so the artist is part of the identity.
    struct ID: Hashable, Sendable {
        let name: String
        let artist: String

        init?(_ track: Track) {
            guard let name = track.tags?.album, !name.isEmpty else { return nil }
            self.name = name
            artist = track.tags?.albumArtist ?? track.tags?.artist ?? ""
        }
    }

    let id: ID
    let count: Int

    static func albums(in tracks: [Track]) -> [FileAlbum] {
        Dictionary(grouping: tracks.compactMap(ID.init), by: \.self)
            .map { FileAlbum(id: $0.key, count: $0.value.count) }
            .sorted { first, second in
                let order = first.id.name.localizedStandardCompare(second.id.name)
                return order == .orderedSame
                    ? first.id.artist.localizedStandardCompare(second.id.artist) == .orderedAscending
                    : order == .orderedAscending
            }
    }

    static func artists(in tracks: [Track]) -> [(name: String, count: Int)] {
        Dictionary(grouping: tracks.compactMap(\.tags?.artist).filter { !$0.isEmpty }, by: \.self)
            .map { ($0.key, $0.value.count) }
            .sorted { $0.0.localizedStandardCompare($1.0) == .orderedAscending }
    }

    /// Disc and track number first. Files without a number follow by name.
    static func sorted(_ tracks: [Track]) -> [Track] {
        tracks.sorted { first, second in
            let left = (first.tags?.disc ?? 1, first.tags?.number ?? .max)
            let right = (second.tags?.disc ?? 1, second.tags?.number ?? .max)
            return left == right ? first.title.localizedStandardCompare(second.title) == .orderedAscending : left < right
        }
    }
}
