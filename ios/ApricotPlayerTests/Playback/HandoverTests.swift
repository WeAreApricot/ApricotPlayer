import AVFoundation
import Foundation
import Testing
@testable import ApricotPlayer

/// The change to the next item in two real engines, muted. Serialized because the audio session is shared.
@Suite(.serialized, .timeLimit(.minutes(3)))
@MainActor
struct HandoverTests {
    private func crossfading(_ seconds: Int = 2, manually: Bool = false) throws -> PlaybackFixture {
        try PlaybackFixture {
            $0.crossfades = true
            $0.crossfadeSeconds = seconds
            $0.crossfadesManually = manually
        }
    }

    @Test func overlapFinishesOldItemOnceAndKeepsPower() async throws {
        let fixture = try crossfading()
        defer { fixture.close() }
        let player = fixture.player
        let first = try fixture.recording("one", seconds: 6)
        let second = try fixture.recording("two", seconds: 30)
        player.playAll([first, second])
        try await fixture.wait("overlap begins") { player.outgoing != nil }
        #expect(player.current == second)
        #expect(player.isPlaying)
        #expect(player.phase == .ready)
        #expect(fixture.library.positions[first.id] == nil)

        var powers: [Float] = []
        try await fixture.wait("overlap ends") {
            if let old = player.outgoing, player.engine.volume > 0 {
                powers.append(old.engine.volume * old.engine.volume + player.engine.volume * player.engine.volume)
            }
            return player.outgoing == nil
        }
        #expect(powers.count > 10)
        #expect(powers.allSatisfy { abs($0 - 1) < 0.02 })
        #expect(player.engine.volume == 1)
        #expect(player.elapsed < 4)
        #expect(fixture.library.history.map(\.id) == [second.id, first.id])
        #expect(fixture.library.counts[first.id] == 1)
        #expect(fixture.library.counts[second.id] == 1)
        #expect(fixture.library.positions[first.id] == nil)
    }

    @Test func pauseHoldsOverlapAndSeekEndsIt() async throws {
        let fixture = try crossfading(3)
        defer { fixture.close() }
        let player = fixture.player
        player.playAll([try fixture.recording("one", seconds: 7), try fixture.recording("two", seconds: 30)])
        try await fixture.wait("overlap runs") { player.outgoing != nil && player.engine.volume > 0.2 }
        let old = try #require(player.outgoing)
        player.interruptionChanged(type: AVAudioSession.InterruptionType.began.rawValue, options: 0)
        #expect(player.engine.rate == 0)
        #expect(old.engine.rate == 0)
        #expect(player.outgoing === old)
        player.interruptionChanged(
            type: AVAudioSession.InterruptionType.ended.rawValue, options: AVAudioSession.InterruptionOptions.shouldResume.rawValue
        )
        #expect(player.engine.rate != 0)
        #expect(old.engine.rate != 0)

        player.seek(to: 20)
        #expect(player.outgoing == nil)
        #expect(old.engine.currentItem == nil)
        #expect(player.engine.volume == 1)
        try await fixture.wait("new item continues") { player.elapsed > 20.2 }
    }

    @Test(arguments: ["repeat", "sleep", "loop", "manual"])
    func plansThatStopHereNeverOverlap(plan: String) async throws {
        let fixture = try crossfading()
        defer { fixture.close() }
        let player = fixture.player
        let first = try fixture.recording("one", seconds: 5)
        player.playAll([first, try fixture.recording("two", seconds: 5)])
        try await fixture.wait("next is prepared") { player.standby?.isReady == true }
        switch plan {
        case "repeat": player.preferences.repeatMode = .one
        case "sleep": player.setSleepTimer(.endOfTrack)
        case "manual": player.preferences.advancesAutomatically = false
        default:
            player.setLoopStart()
            try await fixture.wait("part plays") { player.elapsed > (player.loop.start ?? 0) + 0.8 }
            player.setLoopEnd()
        }
        let deadline = ContinuousClock.now + .seconds(6)
        while ContinuousClock.now < deadline {
            #expect(player.outgoing == nil)
            if player.current != first { break }
            try await Task.sleep(for: .milliseconds(50))
        }
        let stays = plan == "repeat" || plan == "loop"
        #expect((player.current == first) == stays)
        #expect(player.isPlaying == stays)
    }

    @Test func queueEditReplacesPreparedItem() async throws {
        let fixture = try crossfading()
        defer { fixture.close() }
        let player = fixture.player
        player.playAll([try fixture.recording("one", seconds: 6), try fixture.recording("two", seconds: 6)])
        try await fixture.wait("next is prepared") { player.standby?.isReady == true }
        let other = try fixture.recording("other", seconds: 6)
        player.enqueue(other, next: true)
        try await fixture.wait("overlap begins") { player.outgoing != nil }
        #expect(player.current == other)
    }

    @Test func veryShortItemsPlayInOrder() async throws {
        let fixture = try crossfading(10)
        defer { fixture.close() }
        let player = fixture.player
        let tracks = try (1...3).map { try fixture.recording("\($0)", seconds: Double($0) * 0.7) }
        player.playAll(tracks)
        var seen: [String] = []
        try await fixture.wait("queue ends") {
            if let id = player.current?.id, seen.last != id { seen.append(id) }
            return !player.isPlaying
        }
        #expect(seen == tracks.map(\.id))
        #expect(tracks.allSatisfy { fixture.library.counts[$0.id] == 1 })
        #expect(player.outgoing == nil)
        #expect(player.engine.volume == 1)
    }

    @Test func nextOverlapsOnlyWhenChosenAndKeepsPosition() async throws {
        let fixture = try crossfading(1, manually: true)
        defer { fixture.close() }
        let player = fixture.player
        let first = try fixture.recording("one", seconds: 40)
        player.playAll([first, try fixture.recording("two", seconds: 40), try fixture.recording("three", seconds: 40)])
        try await fixture.wait("playing") { player.elapsed > 2 }
        player.next()
        #expect(player.outgoing != nil)
        #expect(player.current?.title == "two")
        #expect((fixture.library.positions[first.id] ?? 0) >= 2)
        try await fixture.wait("overlap ends") { player.outgoing == nil && player.phase == .ready }
        #expect(player.engine.volume == 1)

        player.preferences.crossfadesManually = false
        player.next()
        #expect(player.outgoing == nil)
        #expect(player.current?.title == "three")
    }

    @Test func itemsFollowWithoutPause() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        player.playAll([try fixture.recording("one", seconds: 4), try fixture.recording("two", seconds: 20)])
        try await fixture.wait("start is scheduled") { player.standby?.isScheduled == true }
        let clock = CMClockGetHostTimeClock()
        let old = try #require(player.engine.currentItem)
        let end = try #require(old.timebase).convertTime(old.duration, to: clock).seconds
        try await fixture.wait("next plays") { player.current?.title == "two" && player.elapsed > 1 }
        let new = try #require(player.engine.currentItem?.timebase)
        let start = new.convertTime(.zero, to: clock).seconds
        #expect(abs(start - end) < 0.02, "pause of \(start - end) s")
        #expect(player.isPlaying)
        #expect(player.outgoing == nil)
    }

    @Test func pauseBeforeEndCancelsScheduledStart() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let first = try fixture.recording("one", seconds: 4)
        player.playAll([first, try fixture.recording("two", seconds: 20)])
        try await fixture.wait("start is scheduled") { player.standby?.isScheduled == true }
        let prepared = try #require(player.standby)
        player.pause()
        #expect(prepared.engine.currentItem == nil)
        try await Task.sleep(for: .seconds(2))
        #expect(player.current == first)
        player.resume()
        try await fixture.wait("next plays") { player.current != first && player.phase == .ready && player.elapsed > 0.2 }
        #expect(fixture.library.counts.values.allSatisfy { $0 == 1 })
    }

    @Test func softPauseFadesAndQuickResumeContinues() async throws {
        let fixture = try PlaybackFixture { $0.fadesPause = true }
        defer { fixture.close() }
        let player = fixture.player
        player.play(try fixture.recording("one", seconds: 30))
        try await fixture.wait("playing") { player.elapsed > 0.3 }
        player.toggle()
        #expect(!player.isPlaying)
        #expect(player.engine.rate != 0)
        try await fixture.wait("fades") { player.engine.volume < 0.6 }
        player.toggle()
        #expect(player.isPlaying)
        try await fixture.wait("rises") { player.engine.volume == 1 }
        #expect(player.engine.rate != 0)
        player.toggle()
        try await fixture.wait("stops") { player.engine.rate == 0 }
        #expect(player.engine.volume == 1)

        player.toggle()
        // An interruption never waits for a fade.
        player.toggle()
        player.pause()
        #expect(player.engine.rate == 0)
    }

    @Test func volumeAppliesToEveryEngine() async throws {
        let fixture = try crossfading()
        defer { fixture.close() }
        let player = fixture.player
        player.setVolume(50)
        #expect(player.engine.volume == 0.125)
        player.playAll([try fixture.recording("one", seconds: 5), try fixture.recording("two", seconds: 20)])
        try await fixture.wait("overlap ends") { player.current?.title == "two" && player.outgoing == nil }
        #expect(player.engine.volume == 0.125)
        #expect(fixture.relaunched().engine.volume == 0.125)
    }
}
