import Foundation

struct SmartRule: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var field = SmartField.playCount {
        didSet {
            if field == .tempo, oldValue != .tempo {
                comparison = .between
                (number, upper) = (120, 130)
            } else if field != .tempo, oldValue == .tempo {
                (number, upper) = (1, nil)
            }
            if !field.comparisons.contains(comparison) { comparison = field.comparisons[0] }
        }
    }
    var comparison = SmartComparison.atLeast
    var number = 1
    /// The end of a range. Rules saved by older versions do not have it.
    var upper: Int?
    var text = ""
    var kind = Track.Kind.file

    /// A text rule without text would hide or let through everything.
    var isComplete: Bool {
        switch field {
        case .title, .author: !text.trimmingCharacters(in: .whitespaces).isEmpty
        case .tempo: number > 0 && (comparison != .between || (upper ?? 0) >= number)
        case .playCount, .monthCount, .daysSince, .minutes, .downloadDays: number >= 0
        default: true
        }
    }

    func accepts(_ track: Track, in facts: SmartFacts) -> Bool {
        switch field {
        case .playCount: isWithin(Double(facts.counts[track.id] ?? 0))
        case .monthCount: isWithin(Double(facts.monthCounts[track.id] ?? 0))
        case .daysSince: facts.daysSince[track.id].map { isWithin(Double($0)) } ?? false
        // An unknown duration is neither long nor short.
        case .minutes: track.duration.map { $0.isFinite && $0 > 0 && isWithin($0 / 60) } ?? false
        // Lists show whole numbers, so the rule compares the same ones.
        case .tempo: facts.tempos[track.id].map { isWithin($0.rounded()) } ?? false
        case .title: track.title.localizedStandardContains(query) == (comparison != .excludes)
        case .author: (track.subtitle.localizedStandardContains(query) || track.tags?.artist?.localizedStandardContains(query) == true) == (comparison != .excludes)
        case .kind: (track.kind == kind) == (comparison != .no)
        case .favorite: facts.favorites.contains(track.id) == (comparison != .no)
        case .later: facts.later.contains(track.id) == (comparison != .no)
        case .downloaded: facts.downloaded.contains(track.id) == (comparison != .no)
        case .downloadDays: facts.downloadAges[track.id].map { isWithin(($0 / 86_400).rounded(.down)) } ?? false
        case .started: facts.started.contains(track.id) == (comparison != .no)
        case .episodePlayed: acceptsEpisode(track, in: facts)
        }
    }

    // Anything but an episode is in neither group.
    private func acceptsEpisode(_ track: Track, in facts: SmartFacts) -> Bool {
        guard track.kind == .episode else { return false }
        let isPlayed = facts.episodes[track.id] ?? ((facts.counts[track.id] ?? 0) > 0)
        return isPlayed == (comparison != .no)
    }

    private var query: String { text.trimmingCharacters(in: .whitespaces) }

    private func isWithin(_ value: Double) -> Bool {
        switch comparison {
        case .between: value >= Double(number) && value <= Double(upper ?? number)
        case .atMost: value <= Double(number)
        default: value >= Double(number)
        }
    }
}
