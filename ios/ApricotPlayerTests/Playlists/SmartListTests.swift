import Foundation
import Testing
@testable import ApricotPlayer

struct SmartListTests {
    private let facts = SmartFacts(
        tracks: [
            .sample("Knjiga", author: "Ana", duration: 3600), .sample("Pesem", author: "Bor", duration: 180),
            .sample("Epizoda", author: "Ana", kind: .episode), .sample("Radio", kind: .radio),
        ],
        counts: ["Pesem": 5, "Knjiga": 1, "Radio": 9],
        favorites: ["Pesem", "Epizoda"], later: ["Epizoda"], downloaded: ["Knjiga"], started: ["Knjiga", "Radio"],
        recency: ["Knjiga": 0, "Pesem": 1]
    )

    private func names(_ list: SmartList) -> [String] { list.select(from: facts).map(\.title) }

    @Test(arguments: [
        (SmartRule(field: .playCount, comparison: .atLeast, number: 5), ["Pesem", "Radio"]),
        (SmartRule(field: .playCount, comparison: .atMost, number: 0), ["Epizoda"]),
        // Tracks of unknown length are in neither group.
        (SmartRule(field: .minutes, comparison: .atMost, number: 60), ["Knjiga", "Pesem"]),
        (SmartRule(field: .minutes, comparison: .atLeast, number: 4), ["Knjiga"]),
        (SmartRule(field: .author, comparison: .contains, text: " ana "), ["Knjiga", "Epizoda"]),
        (SmartRule(field: .title, comparison: .excludes, text: "e"), ["Knjiga", "Radio"]),
        (SmartRule(field: .kind, comparison: .no, kind: .file), ["Epizoda", "Radio"]),
        (SmartRule(field: .favorite, comparison: .no), ["Knjiga", "Radio"]),
        (SmartRule(field: .later, comparison: .yes), ["Epizoda"]),
        (SmartRule(field: .downloaded, comparison: .yes), ["Knjiga"]),
        (SmartRule(field: .started, comparison: .yes), ["Knjiga", "Radio"]),
    ])
    func rulesChooseTracks(rule: SmartRule, expected: [String]) {
        #expect(names(SmartList(rules: [rule], order: .library, limit: nil)) == expected)
    }

    @Test func rulesAreJoinedByAllOrAny() {
        var list = SmartList(rules: [SmartRule(field: .favorite, comparison: .yes), SmartRule(field: .downloaded, comparison: .yes)], order: .library)
        #expect(names(list).isEmpty)
        list.matchesAll = false
        #expect(names(list) == ["Knjiga", "Pesem", "Epizoda"])
        list.rules = []
        #expect(names(list).count == 4)
    }

    @Test func theLimitAppliesAfterSorting() {
        #expect(names(SmartList(order: .mostPlayed, limit: 2)) == ["Radio", "Pesem"])
        #expect(names(SmartList(order: .recentlyPlayed, limit: 2)) == ["Knjiga", "Pesem"])
        #expect(names(SmartList(order: .leastPlayed, limit: 1)) == ["Epizoda"])
        #expect(names(SmartList(order: .longest, limit: 1)) == ["Knjiga"])
    }

    @Test func builtInListsLeaveLiveStreamsOutOfUnfinishedAndUnplayed() throws {
        #expect(Set(SmartList.builtIn.map(\.id)).count == SmartList.builtIn.count)
        #expect(names(try #require(SmartList.builtIn.first { $0.name == "Najbolj poslušano" })) == ["Radio", "Pesem", "Knjiga"])
        #expect(names(try #require(SmartList.builtIn.first { $0.name == "Nedokončano" })) == ["Knjiga"])
        #expect(names(try #require(SmartList.builtIn.first { $0.name == "Še neposlušano" })) == ["Epizoda"])
    }

    @Test func changingTheFieldKeepsTheRuleValid() {
        var rule = SmartRule(field: .playCount, comparison: .atMost)
        rule.field = .title
        #expect(rule.comparison == .contains)
        #expect(rule.isComplete == false)
        rule.text = "a"
        #expect(rule.isComplete)
    }
}
