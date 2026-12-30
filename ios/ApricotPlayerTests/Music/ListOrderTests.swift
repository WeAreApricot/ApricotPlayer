import Foundation
import Testing
@testable import ApricotPlayer

struct ListOrderTests {
    private let tracks: [Track] = [.sample("a"), .sample("b"), .sample("c"), .sample("d")]

    private func order(_ order: ListOrder) -> [String] {
        order.sorted(
            tracks, tempos: ["a": SongTempo(bpm: 140), "c": SongTempo(bpm: 90), "d": SongTempo(bpm: 140)],
            added: ["b": .distantPast, "c": .now], track: \.self
        ).map(\.id)
    }

    /// Unknown tracks are last in both directions and equal ones keep their places.
    @Test(arguments: [
        (ListOrder.original, ["a", "b", "c", "d"]), (.slowest, ["c", "a", "d", "b"]), (.fastest, ["a", "d", "c", "b"]),
        (.newest, ["c", "b", "a", "d"]), (.oldest, ["b", "c", "a", "d"]),
    ])
    func ordersPutUnknownTracksLast(order: ListOrder, expected: [String]) {
        #expect(self.order(order) == expected)
    }

    @MainActor @Test func everyListRemembersItsOwnOrder() throws {
        let suite = "sorting-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        ListSorting(list: "one", defaults: defaults).select(.title)
        #expect(ListSorting(list: "one", defaults: defaults).order == .title)
        #expect(ListSorting(list: "two", defaults: defaults).order == .original)
    }
}
