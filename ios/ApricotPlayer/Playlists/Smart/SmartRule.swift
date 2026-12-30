import Foundation

struct SmartRule: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var field = SmartField.playCount {
        didSet {
            if !field.comparisons.contains(comparison) { comparison = field.comparisons[0] }
        }
    }
    var comparison = SmartComparison.atLeast
    var number = 1
    var text = ""
    var kind = Track.Kind.file

    /// A text rule without text would hide or let through everything.
    var isComplete: Bool {
        switch field {
        case .title, .author: !text.trimmingCharacters(in: .whitespaces).isEmpty
        case .playCount, .monthCount, .daysSince, .minutes: number >= 0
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
        case .title: track.title.localizedStandardContains(query) == (comparison != .excludes)
        case .author: track.subtitle.localizedStandardContains(query) == (comparison != .excludes)
        case .kind: (track.kind == kind) == (comparison != .no)
        case .favorite: facts.favorites.contains(track.id) == (comparison != .no)
        case .later: facts.later.contains(track.id) == (comparison != .no)
        case .downloaded: facts.downloaded.contains(track.id) == (comparison != .no)
        case .started: facts.started.contains(track.id) == (comparison != .no)
        }
    }

    private var query: String { text.trimmingCharacters(in: .whitespaces) }

    private func isWithin(_ value: Double) -> Bool {
        comparison == .atMost ? value <= Double(number) : value >= Double(number)
    }
}
