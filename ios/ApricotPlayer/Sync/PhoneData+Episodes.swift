import Foundation

extension BackupPrivacy {
    init(loginFeeds: Set<String>) { self.loginFeeds = loginFeeds }

    /// Also for an episode that is in no list any more.
    func isPrivateEpisode(_ id: String) -> Bool {
        isPrivate(id: id) || PodcastEpisode.feedID(of: id).map(loginFeeds.contains) == true
    }
}

extension PhoneData {
    var privacy: BackupPrivacy {
        BackupPrivacy(loginFeeds: memory.loginFeeds.union(feeds.filter(\.value).keys))
    }

    /// Adds what earlier syncs knew to what the podcasts tell now.
    mutating func recall(_ old: EpisodeMemory?) {
        // A podcast that is still here without its login is public again.
        memory.loginFeeds = (old?.loginFeeds ?? []).filter { feeds[$0] != false }.union(feeds.filter(\.value).keys)
        let privacy = privacy
        let known = Dictionary(everyTrack.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        memory.addresses = positions.keys.reduce(into: [:]) { result, id in
            guard let track = known[id] else {
                result[id] = old?.addresses[id]
                return
            }
            // Later only the ID can tell that an episode is private.
            guard track.kind == .episode, privacy.isPrivateEpisode(id) || !privacy.isPrivate(track) else { return }
            result[id] = SyncAddress.portable(track.url.absoluteString)
        }
    }

    /// Before the first memory nothing tells the address of an episode whose podcast is gone. Any
    /// position missing here could be its own, so none of them counts as deleted.
    func withoutDoubtfulDeletions(_ base: SyncRecords?, after old: EpisodeMemory?) -> SyncRecords? {
        guard old == nil, var base, let shared = base[.positions] else { return base }
        let known = Set(everyTrack.map(\.id))
        guard positions.keys.contains(where: { !known.contains($0) && PodcastEpisode.feedID(of: $0) != nil }) else {
            return base
        }
        let mine = snapshot(hiding: privateAddresses).records[.positions] ?? [:]
        base[.positions] = shared.filter { mine[$0.key] != nil }
        return base
    }
}
