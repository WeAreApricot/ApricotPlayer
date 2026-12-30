import Foundation
import Testing
@testable import ApricotPlayer

struct PlaybackQueueTests {
    private func track(_ name: String, kind: Track.Kind = .direct) throws -> Track {
        Track(title: name, url: try #require(URL(string: "https://example.com/\(name)")), kind: kind)
    }

    private func titles(_ queue: PlaybackQueue) -> [String] { queue.entries.map(\.track.title) }

    @Test func sameTrackTwiceStaysTwoEntries() throws {
        var queue = PlaybackQueue()
        let song = try track("a")
        queue.replace(with: [song, try track("b"), song], startingAt: 0)
        let last = queue.entries[2].id

        #expect(queue.shift(last, by: -1) == 1)
        #expect(queue.entries[1].id == last)
        queue.remove([last])

        #expect(titles(queue) == ["a", "b"])
        #expect(queue.currentIndex == 0)
    }

    @Test func manualEntriesSurviveNewContent() throws {
        var queue = PlaybackQueue()
        queue.replace(with: [try track("a"), try track("b")], startingAt: 0)
        queue.add(try track("later"), next: false)
        queue.add(try track("next"), next: true)
        #expect(titles(queue) == ["a", "next", "b", "later"])

        queue.replace(with: [try track("x"), try track("y")], startingAt: 0)
        #expect(titles(queue) == ["x", "next", "later", "y"])
        #expect(queue.currentEntry?.track.title == "x")
    }

    @Test func playedManualEntryDoesNotReturn() throws {
        var queue = PlaybackQueue()
        queue.add(try track("a"), next: false)
        queue.replace(with: [try track("x")], startingAt: 0)
        #expect(titles(queue) == ["x"])
    }

    @Test func removingCurrentChoosesFollowingThenPreceding() throws {
        var queue = PlaybackQueue()
        queue.replace(with: [try track("a"), try track("b"), try track("c")], startingAt: 1)
        queue.remove([queue.entries[1].id])
        #expect(queue.currentEntry?.track.title == "c")
        queue.remove([queue.entries[1].id])
        #expect(queue.currentEntry?.track.title == "a")
        queue.remove([queue.entries[0].id])
        #expect(queue.currentID == nil)
    }

    @Test(arguments: [(0, 3, ["b", "c", "a"]), (2, 0, ["c", "a", "b"]), (1, 2, ["a", "b", "c"])])
    func moveMatchesListOffsets(from: Int, to: Int, expected: [String]) throws {
        var queue = PlaybackQueue()
        queue.replace(with: [try track("a"), try track("b"), try track("c")], startingAt: 0)
        queue.move(fromOffsets: [from], toOffset: to)
        #expect(titles(queue) == expected)
        #expect(queue.currentEntry?.track.title == "a")
    }

    @Test func boundariesAndWrapping() throws {
        var queue = PlaybackQueue()
        queue.replace(with: [try track("a"), try track("b")], startingAt: 1)
        #expect(queue.nextID(wrapping: false) == nil)
        #expect(queue.nextID(wrapping: true) == queue.entries[0].id)
        #expect(queue.shift(queue.entries[0].id, by: -1) == nil)
        #expect(queue.shift(queue.entries[1].id, by: 1) == nil)
    }

    @Test func shuffleKeepsPlayedPart() throws {
        var queue = PlaybackQueue()
        queue.replace(with: try (0..<20).map { try track("\($0)") }, startingAt: 4)
        let before = queue
        var generator = SystemRandomNumberGenerator()
        queue.shuffleUpcoming(using: &generator)
        #expect(queue.entries.prefix(5) == before.entries.prefix(5))
        #expect(Set(queue.entries) == Set(before.entries))
    }

    @Test func privateAddressesAreNotPersisted() throws {
        var queue = PlaybackQueue()
        let secret = Track(title: "s", url: try #require(URL(string: "https://user:pass@example.com/a")))
        let reference = Track(title: "ref", url: BroadcastReference.station("abc").url, kind: .iptv)
        queue.replace(with: [try track("tv", kind: .iptv), secret, reference, try track("ok")], startingAt: 0)
        #expect(titles(queue.persistable) == ["ref", "ok"])
        #expect(queue.persistable.currentEntry?.track.title == "ref")
    }
}
