import Foundation
import Observation

/// Channels, films and episodes of IPTV that were played last. Only references
/// are saved, never an address, and they stay on this iPhone.
@MainActor @Observable
final class RecentChannels {
    static let shared = RecentChannels()
    private static let maximumCount = 100

    private(set) var tracks: [Track] = []
    @ObservationIgnored private let file: StoredFile<[Track]>
    @ObservationIgnored private var canSave = true

    init(directory: URL = .broadcastDirectory) {
        file = StoredFile(url: directory.appending(path: "iptv-recent.json"))
        switch file.load() {
        case .value(let value): tracks = value
        case .unavailable: canSave = false
        case .missing, .damaged: break
        }
    }

    func played(_ track: Track, keepsHistory: Bool) {
        guard keepsHistory, Self.isChannel(track), tracks.first != track else { return }
        change([track] + tracks.filter { $0.id != track.id }.prefix(Self.maximumCount - 1))
    }

    func remove(_ track: Track) {
        change(tracks.filter { $0.id != track.id })
    }

    func removeAll(of source: String) {
        guard tracks.contains(where: { $0.url.host() == source }) else { return }
        change(tracks.filter { $0.url.host() != source })
    }

    func clear() {
        change([])
    }

    /// Private radio stations use the same kind of reference, but belong to Radio.
    static func isChannel(_ track: Track) -> Bool {
        switch BroadcastReference(track.url) {
        case .item, .provider: true
        case .station, nil: false
        }
    }

    private func change(_ next: [Track]) {
        tracks = next
        // A list that cannot be saved now is still right until the app closes.
        if canSave { try? file.save(next) }
    }
}
