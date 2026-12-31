import AVFoundation
import Foundation
import Testing
@testable import ApricotPlayer

/// Real playback of generated files. Serialized because the audio session is shared.
@Suite(.serialized, .timeLimit(.minutes(2)))
@MainActor
struct QuickPreviewTests {
    @Test func aRandomPartFitsIntoTheRecording() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<50 {
            #expect((0.0...45.0).contains(PreviewSettings.start(duration: 60, length: 15, using: &generator)))
        }
        #expect(PreviewSettings.start(duration: 10, length: 15, using: &generator) == 0)
        #expect(PreviewSettings.start(duration: .nan, length: 15, using: &generator) == 0)
    }

    /// The queue, position and playing state return, and nothing about the previewed recording is written.
    @Test func playbackContinuesWhereItWas() async throws {
        let fixture = try PlaybackFixture { $0.rewindAfterPause = 5 }
        defer { fixture.close() }
        let player = fixture.player
        let preview = QuickPreview(defaults: fixture.defaults)
        preview.isMuted = true
        let playing = [try fixture.recording("one", seconds: 60), try fixture.recording("two", seconds: 60)]
        let other = try fixture.recording("other", seconds: 60)
        player.playAll(playing)
        try await fixture.wait("duration is known") { player.canSeek }
        player.seek(to: 20)
        try await fixture.wait("sound plays") { !player.isSeeking && player.elapsed > 20.2 }

        preview.play(other, player: player)
        try await fixture.wait("preview plays") { preview.phase == .playing }
        #expect(player.isPlaying == false)
        let position = player.elapsed
        try await Task.sleep(for: .milliseconds(300))
        #expect(abs(player.elapsed - position) < 0.3)
        preview.stop()
        #expect(player.isPlaying)
        #expect(abs(player.elapsed - position) < 0.5)
        #expect(player.queue.entries.map(\.track.id) == playing.map(\.id))
        #expect(player.current?.id == playing[0].id)
        #expect(fixture.library.history.map(\.id) == [playing[0].id])
        #expect(fixture.library.positions[other.id] == nil)
        #expect(fixture.library.counts[other.id] == nil)
    }

    @Test func aPausedPlayerStaysPausedAndANewPlaybackWins() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        let preview = QuickPreview(defaults: fixture.defaults)
        preview.isMuted = true
        let track = try fixture.recording("one", seconds: 60)
        let other = try fixture.recording("other", seconds: 60)
        player.play(track)
        try await fixture.wait("sound plays") { player.elapsed > 0.2 }
        player.pause()
        preview.play(other, player: player)
        try await fixture.wait("preview plays") { preview.phase == .playing }
        preview.stop()
        #expect(player.isPlaying == false)

        preview.play(other, player: player)
        try await fixture.wait("preview plays") { preview.phase == .playing }
        player.resume()
        try await fixture.wait("preview ends") { preview.phase == .idle }
        #expect(player.isPlaying)
    }
}
