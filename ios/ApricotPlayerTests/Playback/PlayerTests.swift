import AVFoundation
import Foundation
import Testing
@testable import ApricotPlayer

/// Real AVPlayer playback of generated files. Serialized because the audio session is shared.
@Suite(.serialized, .timeLimit(.minutes(2)))
@MainActor
struct PlayerTests {
    @Test func playsSeeksPausesAndResumesAfterRelaunch() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let track = try fixture.recording("book", seconds: 60)

        player.play(track)
        #expect(player.isPlaying)
        try await fixture.wait("sound advances") { player.elapsed > 0.4 }
        #expect(abs((player.duration ?? 0) - 60) < 0.1)
        #expect(fixture.library.history.map(\.id) == [track.id])

        player.seek(to: 30)
        #expect(player.elapsed == 30)
        try await fixture.wait("seek finishes") { !player.isSeeking && player.elapsed > 30 }
        #expect(player.elapsed < 35)
        player.toggle()
        #expect(!player.isPlaying)
        #expect(player.engine.rate == 0)
        let saved = try #require(fixture.library.positions[track.id])
        #expect(saved >= 30)

        // A deliberate jump back is the position to resume.
        player.seek(to: 12)
        try await fixture.wait("queue is stored") { PlaybackSessionStore(fileURL: fixture.folder.appending(path: "queue.json")).load() != nil }
        let next = fixture.relaunched()
        #expect(next.current?.id == track.id)
        #expect(next.elapsed == 12)
        #expect(!next.isPlaying)
        next.toggle()
        try await fixture.wait("resumes at the saved place") { next.phase == .ready && next.elapsed > 12.2 }
        #expect(next.elapsed < 20)
        next.stop()
        #expect(next.current?.id == track.id)
        #expect(next.phase == .idle)
    }

    @Test func endAdvancesClearsPositionAndStopsAtLast() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let first = try fixture.recording("one", seconds: 1.5)
        let second = try fixture.recording("two", seconds: 1.5)

        player.playAll([first, second, first])
        let ids = player.queue.entries.map(\.id)
        try await fixture.wait("second entry") { player.queue.currentID == ids[1] && player.phase == .ready }
        #expect(player.isPlaying)
        #expect(fixture.library.positions[first.id] == nil)
        try await fixture.wait("duplicate entry") { player.queue.currentID == ids[2] && player.phase == .ready }
        try await fixture.wait("end of the queue") { !player.isPlaying }
        #expect(player.queue.currentID == ids[2])
        #expect(player.elapsed < 0.1)

        player.toggle()
        try await fixture.wait("last entry plays again") { player.elapsed > 0.3 }
    }

    @Test func sleepAtEndPreparesNextWithoutSound() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let second = try fixture.recording("two", seconds: 5)
        player.playAll([try fixture.recording("one", seconds: 1.5), second])
        player.setSleepTimer(.endOfTrack)
        try await fixture.wait("next is selected") { player.current == second }
        #expect(!player.isPlaying)
        #expect(player.phase == .idle)
        #expect(player.sleepTimer == .off)
    }

    @Test func chapterTimerBelongsToOneQueueEntry() throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let track = try fixture.recording("book", seconds: 5)
        fixture.player.playAll([track, track])
        fixture.player.setSleepTimer(.endOfChapter(stopAt: 3))
        fixture.player.next()
        #expect(fixture.player.sleepTimer == .off)
    }

    @Test func timedSleepPausesAndRestoresVolume() async throws {
        let fixture = try PlaybackFixture { $0.fadesBeforeSleep = true }
        defer { fixture.close() }
        let player = fixture.player
        player.play(try fixture.recording("book", seconds: 60))
        try await fixture.wait("playing") { player.elapsed > 0.2 }
        player.setSleepTimer(.until(.now.addingTimeInterval(1.5)))
        try await fixture.wait("fades") { player.engine.volume < 0.2 }
        try await fixture.wait("pauses") { !player.isPlaying }
        #expect(player.engine.volume == 1)
        #expect(player.sleepTimer == .off)
    }

    @Test func loopRepeatsAndJumpOutsideEndsIt() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        player.play(try fixture.recording("book", seconds: 60), at: 10)
        try await fixture.wait("start") { player.elapsed > 10.2 }
        player.setLoopStart()
        let start = try #require(player.loop.start)
        try await fixture.wait("part plays") { player.elapsed > start + 1 }
        player.setLoopEnd()
        let end = try #require(player.loop.end)

        var returns = 0
        var previous = player.elapsed
        try await fixture.wait("repeats twice") {
            if player.elapsed < previous - 0.5 { returns += 1 }
            previous = player.elapsed
            #expect(player.elapsed < end + 0.6)
            return returns >= 2
        }
        player.seek(to: 40)
        #expect(player.loop == LoopRange())
    }

    @Test func undoReturnsBeforeQuickJumps() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        player.play(try fixture.recording("book", seconds: 60), at: 20)
        try await fixture.wait("ready") { player.phase == .ready }
        player.pause()
        let origin = player.elapsed
        player.skipForward()
        player.skipBack()
        player.undoJump()
        #expect(player.elapsed == origin)
    }

    @Test func interruptionResumesOnlyWhenAllowedAndWanted() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let began = AVAudioSession.InterruptionType.began.rawValue
        let ended = AVAudioSession.InterruptionType.ended.rawValue
        let resume = AVAudioSession.InterruptionOptions.shouldResume.rawValue
        player.play(try fixture.recording("book", seconds: 60))
        try await fixture.wait("playing") { player.elapsed > 0.2 }

        player.interruptionChanged(type: began, options: 0)
        #expect(!player.isPlaying)
        player.interruptionChanged(type: ended, options: resume)
        #expect(player.isPlaying)

        player.interruptionChanged(type: began, options: 0)
        player.interruptionChanged(type: ended, options: 0)
        #expect(!player.isPlaying)

        player.toggle()
        player.interruptionChanged(type: began, options: 0)
        player.pause()
        player.interruptionChanged(type: ended, options: resume)
        #expect(!player.isPlaying)

        player.toggle()
        player.routeChanged(reason: AVAudioSession.RouteChangeReason.oldDeviceUnavailable.rawValue)
        #expect(!player.isPlaying)
    }

    @Test func mediaResetWaitsForListenerAndResumesOnNewEngine() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let oldEngine = player.engine
        player.play(try fixture.recording("book", seconds: 30), at: 10)
        try await fixture.wait("playing") { player.elapsed > 10.1 }
        player.mediaServicesReset()
        #expect(!player.isPlaying)
        #expect(player.engine !== oldEngine)
        #expect(player.elapsed >= 10)
        player.resume()
        try await fixture.wait("playing on replacement engine") { player.phase == .ready && player.elapsed > 10.5 }
    }

    @Test func missingFileReportsErrorAndKeepsQueue() throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let track = Track(title: "lost", url: fixture.folder.appending(path: "lost.mp3"), kind: .file)
        fixture.library.positions[track.id] = 42
        fixture.player.play(track)
        #expect(fixture.player.phase == .failed)
        #expect(!fixture.player.isPlaying)
        #expect(fixture.library.message == fixture.player.errorText)
        #expect(fixture.player.current == track)
        #expect(fixture.library.positions[track.id] == 42)
        fixture.player.acknowledgeError()
        #expect(fixture.library.message == nil)
        #expect(fixture.player.errorText != nil)
    }

    @Test func unreadableMediaFails() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let url = fixture.folder.appending(path: "broken.mp3")
        try Data("not audio".utf8).write(to: url)
        fixture.player.play(Track(title: "broken", url: url, kind: .file))
        try await fixture.wait("failure") { fixture.player.phase == .failed }
        #expect(!fixture.player.isPlaying)
        #expect(fixture.player.errorText != nil)
    }

    @Test func removingPlayingEntryContinuesWithNext() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let second = try fixture.recording("two", seconds: 30)
        player.playAll([try fixture.recording("one", seconds: 30), second])
        try await fixture.wait("playing") { player.elapsed > 0.2 }
        player.removeEntries([player.queue.entries[0].id])
        #expect(player.current == second)
        try await fixture.wait("next plays") { player.phase == .ready && player.elapsed > 0.2 }
        player.clearQueue()
        #expect(player.current == nil)
        #expect(!player.isPlaying)
        #expect(player.engine.currentItem == nil)
    }

    @Test func enqueueNeverStartsSound() throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let track = try fixture.recording("one", seconds: 2)
        fixture.player.enqueue(track, next: false)
        #expect(fixture.player.current == track)
        #expect(!fixture.player.isPlaying)
        #expect(fixture.player.phase == .idle)
    }

    @Test func silenceIsSkippedAndSoundReturns() async throws {
        // Boost is on only so that the test can hear the output.
        let fixture = try PlaybackFixture {
            $0.skipsSilence = true
            $0.voiceBoost = 3
        }
        defer { fixture.close() }
        let player = fixture.player
        let started = ContinuousClock.now
        player.play(try fixture.recording("speech", seconds: 20, silence: 2..<12))
        try await fixture.wait("passes the pause") { player.elapsed > 13 }
        #expect(ContinuousClock.now - started < .seconds(8))
        #expect(player.isPlaying)
        #expect(player.engine.rate == 1)
        #expect(player.processor?.isSilent == false)
    }

    @Test func shortPausesStay() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let long = try fixture.recording("long", seconds: 6, silence: 2..<4)
        let short = try fixture.recording("short", seconds: 6, silence: 2..<2.4)
        let found = try await SilenceScanner.pauses(in: long.url, from: 0, to: 6)
        #expect(found.count == 1)
        #expect(abs((found.first?.lowerBound ?? 0) - 2) < 0.03)
        #expect(abs((found.first?.upperBound ?? 0) - 4) < 0.03)
        #expect(try await SilenceScanner.pauses(in: short.url, from: 0, to: 6).isEmpty)
    }

    @Test func limiterKeepsPeaksBelowFullScale() {
        #expect(AudioProcessor.limit(0.5) == 0.5)
        #expect(AudioProcessor.limit(4) <= 1)
        #expect(AudioProcessor.limit(-4) >= -1)
        #expect(AudioProcessor.limit(0.9) > 0.8)
    }

    @Test func speedChangeKeepsPauseAndAppliesWhilePlaying() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        player.play(try fixture.recording("book", seconds: 60))
        try await fixture.wait("playing") { player.elapsed > 0.2 }
        player.setRate(1.5)
        #expect(player.engine.rate == 1.5)
        player.pause()
        player.setRate(2)
        #expect(player.engine.rate == 0)
        player.toggle()
        #expect(player.engine.rate == 2)
        #expect(fixture.relaunched().preferences.rate == 2)
    }
}
