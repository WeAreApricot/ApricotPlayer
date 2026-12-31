import Foundation
import Testing
@testable import ApricotPlayer

struct PodcastChaptersTests {
    @Test func feedChaptersKeepNamesTimesAndLinkedFile() throws {
        let document = try PodcastFeedParser.parse(Data("""
        <rss xmlns:psc="http://podlove.org/simple-chapters" xmlns:podcast="https://podcastindex.org/namespace/1.0"><channel><title>T</title>
        <item><title>A</title><guid>a</guid><enclosure url="https://example.com/a.mp3"/><itunes:duration xmlns:itunes="i">10:00</itunes:duration>
        <psc:chapters version="1.2"><psc:chapter start="00:00:00.000" title="Uvod"/><psc:chapter start="00:02:30.500" title="Pogovor"/></psc:chapters></item>
        <item><title>B</title><guid>b</guid><enclosure url="https://example.com/b.mp3"/>
        <podcast:chapters url="/b.json" type="application/json+chapters"/></item></channel></rss>
        """.utf8), sourceURL: URL(string: "https://example.com/feed")!, feedID: "example.com/feed")
        let chapters = PodcastChapters.inline(document.episodes[0])
        #expect(chapters.map(\.title) == ["Uvod", "Pogovor"])
        #expect(chapters.map(\.start) == [0, 150.5])
        #expect(chapters.map(\.end) == [150.5, 600])
        #expect(PodcastChapters.address(document.episodes[1])?.absoluteString == "https://example.com/b.json")
    }

    @Test func linkedFileLeavesOutHiddenAndDamagedChapters() throws {
        let data = Data("""
        {"version":"1.2.0","chapters":[{"startTime":90,"title":"Druga"},{"startTime":0,"title":"Prva"},
        {"startTime":30,"title":"Slika","toc":false},{"startTime":-4,"title":"Napaka"},{"title":"Brez časa"}]}
        """.utf8)
        let chapters = try PodcastChapters.parse(data, duration: 120)
        #expect(chapters.map(\.title) == ["Prva", "Druga"])
        #expect(chapters.map(\.end) == [90, 120])
        #expect(throws: PodcastError.invalidChapters) { try PodcastChapters.parse(Data("<html>".utf8), duration: nil) }
    }
}
