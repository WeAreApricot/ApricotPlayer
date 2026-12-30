import Foundation
import Testing
@testable import ApricotPlayer

@Suite(.serialized, .timeLimit(.minutes(1)))
@MainActor
struct PlayerCommandTests {
    @Test func quickPositionsBelongToItemAndSurviveRelaunch() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let book = try fixture.recording("book", seconds: 60)
        let other = try fixture.recording("other", seconds: 60)
        player.play(book, at: 20)
        try await fixture.wait("ready") { player.phase == .ready && player.elapsed >= 20 }
        player.pause()
        let place = player.elapsed
        player.setQuickPosition(10)
        player.seek(toPercent: 50)
        #expect(player.elapsed == 30)
        player.openQuickPosition(10)
        #expect(player.elapsed == place)
        #expect(player.quickPositions[10, other] == nil)
        #expect(fixture.relaunched().quickPositions[10, book] == place)
        // The stored data names no address.
        let stored = try #require(fixture.defaults.data(forKey: "playback.quickPositions"))
        #expect(!String(decoding: stored, as: UTF8.self).contains("book"))
    }

    @Test func resetReturnsToDefaultPitch() throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        player.sound.value.defaultPitch = -2
        player.setPitch(40)
        #expect(player.sound.value.pitch == 12)
        player.setRate(1.5)
        player.resetSpeedAndPitch()
        #expect(player.rate == 1)
        #expect(player.sound.value.pitch == -2)
        #expect(fixture.relaunched().sound.value.pitch == -2)
    }

    @Test func numberOutsideQueueChangesNothing() throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        player.playAll([try fixture.recording("one", seconds: 5), try fixture.recording("two", seconds: 5)])
        player.playEntry(number: 0)
        player.playEntry(number: 3)
        #expect(player.current?.title == "one")
        player.playEntry(number: 2)
        #expect(player.current?.title == "two")
    }
}
