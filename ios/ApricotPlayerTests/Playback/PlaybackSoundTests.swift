import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
struct PlaybackSoundTests {
    @Test func damagedValuesDoNotResetTheOthers() throws {
        let json = #"{"isEqualizerEnabled":true,"gains":[1,2],"replayGain":"album","customGains":[99,0,0,0,0,0,0,0,0,0,0,0,0,0,-99]}"#
        let sound = try JSONDecoder().decode(PlaybackSound.self, from: Data(json.utf8))
        #expect(sound.isEqualizerEnabled)
        #expect(sound.gains == PlaybackSound.flatGains)
        #expect(sound.replayGain == .album)
        #expect(sound.customGains?.first == 12)
        #expect(sound.customGains?.last == -12)
    }

    @Test func presetKeepsTheListenersOwnBands() {
        var sound = PlaybackSound()
        #expect(sound.preset == .flat)
        #expect(!sound.offersCustom)
        sound.gains[3] = 5
        let own = sound.gains
        #expect(sound.preset == nil)
        sound.preset = .bass
        #expect(sound.gains == EqualizerPreset.bass.gains)
        sound.preset = .night
        sound.preset = nil
        #expect(sound.gains == own)
    }

    @Test func choicesSurviveRelaunch() throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        #expect(!fixture.player.sound.value.needsProcessing)
        fixture.player.sound.value.isEqualizerEnabled = true
        fixture.player.sound.value.preset = .speech
        fixture.player.sound.value.replayGain = .track
        #expect(fixture.relaunched().sound.value == fixture.player.sound.value)
    }

    @Test func processorIsAddedOnlyWhenTurnedOn() async throws {
        let fixture = try PlaybackFixture()
        defer { fixture.close() }
        let player = fixture.player
        player.play(try fixture.recording("song", seconds: 30))
        try await fixture.wait("playing") { player.elapsed > 0.3 }
        #expect(player.sound.status == .ready)
        #expect(player.processor == nil)

        player.sound.value.preset = .bass
        #expect(player.processor == nil)
        player.sound.value.isEqualizerEnabled = true
        try await fixture.wait("equalizer is installed") { player.engine.currentItem?.audioMix != nil }
        let position = player.elapsed
        try await fixture.wait("sound continues") { player.elapsed > position + 0.3 }

        player.sound.value.replayGain = .track
        try await fixture.wait("tags are read") { player.sound.tags != nil }
        #expect(player.sound.replayGain == nil)
        #expect(player.isPlaying)
    }
}
