/// What the listening home could show now. A recording appears only in the most useful section.
struct HomeLists {
    private(set) var tracks: [HomeSection: [Track]] = [:]

    init(resume: Track? = nil, new: [Track] = [], positions: [String: Double] = [:], all: [Track] = [],
         later: [Track] = [], history: [Track] = []) {
        let resumeID = resume?.id
        let new = new.filter { $0.id != resumeID }
        let elsewhere = Set(new.map(\.id)).union(later.map(\.id))
        // What was heard last comes first; the rest follows in the order of the library.
        var seen = elsewhere
        let unfinished = (history + all).filter {
            !$0.isLive && $0.id != resumeID && (positions[$0.id] ?? 0) > 0 && seen.insert($0.id).inserted
        }
        tracks[.resume] = resume.map { [$0] } ?? []
        tracks[.new] = new
        tracks[.unfinished] = unfinished
        tracks[.later] = later.filter { $0.id != resumeID }
        tracks[.recent] = history.filter { $0.id != resumeID && !seen.contains($0.id) }
    }

    @MainActor init(library: Library, podcasts: PodcastStore) {
        self.init(resume: library.last, new: podcasts.newEpisodes.compactMap(\.track), positions: library.positions,
                  all: library.allTracks, later: library.later, history: library.history)
    }
}
