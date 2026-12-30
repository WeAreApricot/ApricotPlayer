import Foundation
import Testing
@testable import ApricotPlayer

struct ReplayGainTests {
    @Test func readsNamesOfAllFormats() {
        var tags = ReplayGain()
        tags.read(name: "REPLAYGAIN_TRACK_GAIN", text: "-7.25 dB")
        tags.read(name: "com.apple.iTunes.replaygain_album_gain", text: "-6,5 DB ")
        #expect(tags.decibels(for: .track) == -7.25)
        #expect(tags.decibels(for: .album) == -6.5)
        #expect(tags.decibels(for: .off) == nil)
    }

    @Test func missingKindUsesTheOther() {
        #expect(ReplayGain(trackGain: -3).decibels(for: .album) == -3)
        #expect(ReplayGain(albumGain: -4).decibels(for: .track) == -4)
        #expect(ReplayGain().decibels(for: .track) == nil)
    }

    @Test func raisesOnlyAsFarAsThePeakAllows() throws {
        #expect(ReplayGain(trackGain: 6).decibels(for: .track) == 0)
        let limited = try #require(ReplayGain(trackGain: 9, trackPeak: 0.5).decibels(for: .track))
        #expect(abs(limited - 6.02) < 0.01)
        #expect(ReplayGain(trackGain: 6, trackPeak: 1.2).decibels(for: .track) == 0)
    }

    @Test(arguments: ["", "dB", "nan", "inf dB", "-900 dB", "loud"])
    func ignoresDamagedGain(text: String) {
        var tags = ReplayGain()
        tags.read(name: "replaygain_track_gain", text: text)
        #expect(tags == ReplayGain())
    }

    @Test func ignoresDamagedPeak() {
        var tags = ReplayGain()
        tags.read(name: "replaygain_track_peak", text: "0")
        tags.read(name: "replaygain_track_peak", text: "-1")
        #expect(tags.trackPeak == nil)
    }
}
