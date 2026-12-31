import Foundation
import Testing
@testable import ApricotPlayer

struct TranscriptParserTests {
    @Test func readsSubRipWithWindowsLineEndings() throws {
        let cues = try TranscriptParser.parse("1\r\n00:00:01,500 --> 00:00:03,000\r\n<i>Dober</i> dan,\r\nkako si?\r\n\r\n2\r\n01:00:00,000 --> 01:00:02,000\r\n{\\an8}Konec\r\n")
        #expect(cues.map(\.text) == ["Dober dan, kako si?", "Konec"])
        #expect(cues.map(\.start) == [1.5, 3600])
        #expect(cues[0].end == 3)
    }

    @Test func readsWebVTTWithNotesSettingsAndVoices() throws {
        let cues = try TranscriptParser.parse("""
        WEBVTT

        NOTE To ni podnapis

        uvod
        00:02.000 --> 00:04.250 align:start position:0%
        <v Ana>Mačke &amp; psi <00:03.000>a < b
        """)
        #expect(cues == [TranscriptCue(id: 0, start: 2, end: 4.25, text: "Ana: Mačke & psi a < b")])
    }

    @Test func separatesCuesWithoutABlankLineAndSortsThem() throws {
        let cues = try TranscriptParser.parse("""
        1
        00:00:05,000 --> 00:00:06,000
        Drugi
        2
        00:00:01,000 --> 00:00:02,000
        Prvi
        """)
        #expect(cues.map(\.text) == ["Prvi", "Drugi"])
        #expect(cues.map(\.id) == [0, 1])
    }

    @Test(arguments: ["", "Samo besedilo", "00:00:05,000 --> 00:00:01,000\nObrnjeno", "xx --> yy\nNapaka"])
    func rejectsFilesWithoutUsableCues(text: String) {
        #expect(throws: AudioToolError.invalidTranscript) { try TranscriptParser.parse(text) }
    }

    @Test(arguments: [String.Encoding.utf8, .utf16, .windowsCP1250])
    func keepsSlovenianLetters(encoding: String.Encoding) throws {
        let data = try #require("1\n00:00:01,000 --> 00:00:02,000\nČešnja žari".data(using: encoding))
        #expect(try TranscriptParser.parse(data).first?.text == "Češnja žari")
    }

    @Test func findsOnlyTheCueThatIsStillActive() {
        let cues = [
            TranscriptCue(id: 0, start: 1, end: 2, text: "a"),
            TranscriptCue(id: 1, start: 4, end: 6, text: "b")
        ]
        let found = [0.5, 1, 2, 3, 4, 5.9, 6].map { TranscriptParser.activeCue(at: $0, in: cues)?.id }
        #expect(found == [nil, 0, nil, nil, 1, 1, nil])
    }
}
