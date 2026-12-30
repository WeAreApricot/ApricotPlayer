import Foundation

/// A list that chooses its tracks by rules every time it opens.
struct SmartList: Identifiable, Codable, Hashable, Sendable {
    var id = UUID()
    var name = ""
    var matchesAll = true
    var rules: [SmartRule] = []
    var order = SmartOrder.mostPlayed
    /// `nil` for no limit.
    var limit: Int? = 50

    var usesTempo: Bool { rules.contains { $0.field == .tempo } || order == .slowest || order == .fastest }
    var usesEpisodes: Bool { rules.contains { $0.field == .episodePlayed } }

    /// Without rules every track fits.
    func select(from facts: SmartFacts, using generator: inout some RandomNumberGenerator) -> [Track] {
        let chosen = facts.tracks.filter { track in
            if rules.isEmpty { return true }
            return matchesAll
                ? rules.allSatisfy { $0.accepts(track, in: facts) }
                : rules.contains { $0.accepts(track, in: facts) }
        }
        let sorted = order.sorted(chosen, facts: facts, using: &generator)
        return limit.map { Array(sorted.prefix(max($0, 0))) } ?? sorted
    }

    func select(from facts: SmartFacts) -> [Track] {
        var generator = SystemRandomNumberGenerator()
        return select(from: facts, using: &generator)
    }

    /// The same rules in a new list of the user.
    func copy() -> SmartList {
        var list = self
        list.id = UUID()
        for index in list.rules.indices { list.rules[index].id = UUID() }
        return list
    }
}
