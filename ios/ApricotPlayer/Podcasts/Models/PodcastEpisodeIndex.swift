import Foundation

/// Finds the stored counterpart of a downloaded episode; each one can be used once.
struct PodcastEpisodeIndex {
    private let episodes: [PodcastEpisode]
    private var used: Set<Int> = []
    private var byID: [String: Int] = [:]
    private var byMedia: [URL: Int] = [:]
    private var byGUID: [String: Int] = [:]

    init(_ episodes: [PodcastEpisode]) {
        self.episodes = episodes
        var sharedGUIDs: Set<String> = []
        for (offset, episode) in episodes.enumerated() {
            byID[episode.id] = offset
            if let url = episode.mediaURL, byMedia[url] == nil { byMedia[url] = offset }
            guard !episode.guid.isEmpty else { continue }
            if byGUID.updateValue(offset, forKey: episode.guid) != nil { sharedGUIDs.insert(episode.guid) }
        }
        for guid in sharedGUIDs { byGUID[guid] = nil }
    }

    var remaining: [PodcastEpisode] {
        episodes.enumerated().filter { !used.contains($0.offset) }.map(\.element)
    }

    mutating func take(_ episode: PodcastEpisode) -> PodcastEpisode? {
        let candidates = [byID[episode.id], byGUID[episode.guid], episode.mediaURL.flatMap { byMedia[$0] }]
        guard let match = candidates.compactMap(\.self).first(where: { !used.contains($0) }) else { return nil }
        used.insert(match)
        return episodes[match]
    }
}
