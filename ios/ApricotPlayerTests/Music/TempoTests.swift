import Foundation
import Testing
@testable import ApricotPlayer

struct TempoTests {
    @Test(arguments: [
        (128.0, nil, 128.0), (55, nil, 110), (65, nil, 65), (62, 124, 124), (32, 128, 64), (52, 156, 52), (55, 90, nil)
    ] as [(Double, Double?, Double?)])
    func slowMeasurementsAreExplainedByTheTag(measured: Double, named: Double?, expected: Double?) {
        #expect(TempoRules.likely(measured, named: named) == expected)
    }

    @Test func onlySectionsThatAgreeCount() {
        #expect(TempoRules.agreed([120, 121, 90], named: nil) == 120.5)
        #expect(TempoRules.agreed([120, nil, 90], named: nil) == nil)
        #expect(TempoRules.agreed([120, nil, 90], named: 91) == 90)
        #expect(TempoRules.sorting([nil, nil, nil], named: 100) == SongTempo(bpm: 100, isApproximate: true))
    }

    /// The same cases as in the tests of the computer version.
    @Test(arguments: [
        ([87.0, 174, 174.4], 87.0, 174.0, false), ([119, 140, 155], 155, 155, false), ([44.7, 44.7, 44.7], 90, 89, false),
        ([90.1, 44.7, 80], 90.1, 90, false), ([65, 65, 65], 130, 130, false), ([45, 45, 45], 180, 90, false),
        ([87, 87, 87], 174, 87, false), ([65, 65, 65], 65, 65, false), ([55, 55, 55], 165, 55, false),
        ([45, 45, 45], 120, 120, true), ([50, 50, 50], nil, 100, false),
    ] as [([Double], Double?, Double, Bool)])
    func sortingMatchesTheComputer(sections: [Double], named: Double?, expected: Double, isApproximate: Bool) throws {
        let tempo = try #require(TempoRules.sorting(sections, named: named))
        #expect(tempo.bpm.rounded() == expected)
        #expect(tempo.isApproximate == isApproximate)
    }

    @Test func correctingGoesThroughEveryChoiceAndReturns() throws {
        let sections: [Double?] = [120, 121, 90]
        let count = TempoRules.choices(sections, named: nil, now: 120.5).count
        #expect(count == 4)
        var now = 120.5
        for _ in 0..<count { now = try #require(TempoRules.next(after: now, sections: sections, named: nil)) }
        #expect(now == 120.5)
    }

    @Test(arguments: [84.0, 100, 128, 150])
    func theBeatOfASectionIsFound(bpm: Double) throws {
        let found = try #require(TempoEstimator.tempo(of: ClickTrack.samples(bpm: bpm, seconds: 12)))
        #expect(TempoRules.isSame(found, bpm))
    }

    @Test func silenceHasNoTempo() {
        #expect(TempoEstimator.tempo(of: Array(repeating: 0, count: 132_300)) == nil)
    }

    /// Only the chosen part of a shared file counts.
    @Test func aPartOfAFileIsMeasuredOnItsOwn() async throws {
        let url = URL.temporaryDirectory.appending(path: "tempo-\(UUID().uuidString).wav")
        defer { try? FileManager.default.removeItem(at: url) }
        try ClickTrack.write(ClickTrack.samples(bpm: 100, seconds: 40) + ClickTrack.samples(bpm: 140, seconds: 40), to: url)
        let measured = try await TempoAnalyzer.measure(LocalFile(url: url, segment: MediaSegment(start: 40, end: 80)))
        let tempo = try #require(TempoRules.sorting(measured.sections, named: nil))
        #expect(TempoRules.isSame(tempo.bpm, 140))
        #expect(measured.fileDate != nil)
    }

    @Test func tapsIgnoreAMissedBeatAndRestartAfterAPause() throws {
        var tap = TempoTap()
        for time in [0, 0.5, 1, 1.5, 2.5, 3] { tap.tap(at: time) }
        #expect(abs(try #require(tap.bpm) - 120) < 0.01)
        tap.tap(at: 10)
        #expect(tap.bpm == nil)
    }

    @Test func tagsWithoutARealTempoAreIgnored() {
        #expect(TempoTag.parse(" 127,5 ") == 127.5)
        #expect(TempoTag.parse("0") == nil)
        #expect(TempoTag.parse("fast") == nil)
    }
}
