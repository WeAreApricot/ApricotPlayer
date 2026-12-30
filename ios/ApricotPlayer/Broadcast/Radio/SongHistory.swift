import Foundation
import Observation

/// Songs of the stations the listener played, newest first. Kept on this iPhone.
@MainActor @Observable
final class SongHistory {
    static let shared = SongHistory()
    private static let maximumCount = 500

    private(set) var songs: [Song] = []
    @ObservationIgnored private let file: StoredFile<[Song]>
    @ObservationIgnored private var canSave = true

    init(directory: URL = .broadcastDirectory) {
        file = StoredFile(url: directory.appending(path: "songs.json"))
        switch file.load() {
        case .value(let value): songs = value
        case .unavailable: canSave = false
        case .missing, .damaged: break
        }
    }

    /// Whether the item is a radio station, also one with a private address.
    static func isStation(_ track: Track) -> Bool {
        if case .station = BroadcastReference(track.url) { return true }
        return track.kind == .radio
    }

    func heard(_ title: String, on station: Track, at date: Date = .now, keepsHistory: Bool) {
        let title = title.trimmed
        // Some stations send an address instead of a title, which may hold a login.
        guard keepsHistory, Self.isStation(station), !title.isEmpty, !title.contains("://") else { return }
        // A reconnected stream repeats the song it was playing.
        if let last = songs.first(where: { $0.station.id == station.id }), last.title == title,
           date.timeIntervalSince(last.date) < 1800 { return }
        change([Song(title: title, date: date, station: station)] + songs.prefix(Self.maximumCount - 1))
    }

    func remove(_ song: Song) {
        change(songs.filter { $0.id != song.id })
    }

    func clear() {
        change([])
    }

    private func change(_ next: [Song]) {
        songs = next
        if canSave { try? file.save(next) }
    }
}
