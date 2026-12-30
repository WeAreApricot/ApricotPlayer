import Foundation
import Testing
@testable import ApricotPlayer

struct PodcastFeedParserTests {
    private let source = URL(string: "https://example.com/show/feed.xml")!

    private func parse(_ xml: String) throws -> PodcastFeedDocument {
        try PodcastFeedParser.parse(Data(xml.utf8), sourceURL: source, feedID: "example.com/show/feed.xml")
    }

    @Test func rssKeepsMetadataAndResolvesRelativeAddresses() throws {
        let document = try parse("""

        <?xml version="1.0"?>
        <rss xmlns:itunes="http://www.itunes.com/dtds/podcast-1.0.dtd" xmlns:atom="http://www.w3.org/2005/Atom" xmlns:content="c"><channel>
        <atom:link href="https://example.com/self" rel="self"/><title>Oddaja &amp; gost</title><link>/show</link>
        <itunes:author>Ana</itunes:author><itunes:image href="/cover.jpg"/>
        <item><title>Prva</title><guid isPermaLink="false">one</guid><pubDate>Tue, 03 Jun 2025 10:00:00 +0200</pubDate>
        <enclosure url="audio/1.mp3" type="audio/mpeg" length="1"/><itunes:duration>1:02:03</itunes:duration>
        <description>Kratko</description><content:encoded><![CDATA[<p>Pozdrav&nbsp;svet</p><ul><li>Prvo</li></ul>]]></content:encoded></item>
        </channel></rss>
        """)
        let episode = try #require(document.episodes.first)
        #expect(document.title == "Oddaja & gost")
        #expect(document.author == "Ana")
        #expect(document.siteURL?.absoluteString == "https://example.com/show")
        #expect(document.artwork?.absoluteString == "https://example.com/cover.jpg")
        #expect(episode.mediaURL?.absoluteString == "https://example.com/show/audio/1.mp3")
        #expect(episode.duration == 3723)
        #expect(episode.published == Date(timeIntervalSince1970: 1_748_937_600))
        #expect(episode.summary == "Pozdrav svet\n\n• Prvo")
    }

    @Test func atomReadsEnclosureAndAuthor() throws {
        let document = try parse("""
        <feed xmlns="http://www.w3.org/2005/Atom"><title>Atom</title><author><name>Bor</name></author>
        <link rel="self" href="/feed"/><link href="https://example.com/"/>
        <entry><id>a</id><title>Vnos</title><updated>2025-06-03T08:00:00Z</updated><link href="/a"/>
        <link rel="enclosure" type="audio/mpeg" href="/a.mp3"/></entry></feed>
        """)
        let episode = try #require(document.episodes.first)
        #expect(document.author == "Bor")
        #expect(document.siteURL?.absoluteString == "https://example.com/")
        #expect(episode.mediaURL?.absoluteString == "https://example.com/a.mp3")
        #expect(episode.pageURL?.absoluteString == "https://example.com/a")
        #expect(episode.published == Date(timeIntervalSince1970: 1_748_937_600))
    }

    @Test func pictureIsNotTreatedAsAudio() throws {
        let document = try parse("""
        <rss><channel><title>T</title><item><title>Članek</title><link>https://example.com/a</link>
        <media:content xmlns:media="m" url="https://example.com/a.jpg" medium="image"/></item></channel></rss>
        """)
        #expect(document.episodes.first?.mediaURL == nil)
        #expect(document.episodes.first?.pageURL != nil)
    }

    @Test func repeatedGUIDsDoNotMergeDifferentEpisodes() throws {
        let document = try parse("""
        <rss><channel><title>T</title>
        <item><title>A</title><guid>same</guid><enclosure url="https://example.com/a.mp3"/></item>
        <item><title>B</title><guid>same</guid><enclosure url="https://example.com/b.mp3"/></item>
        </channel></rss>
        """)
        #expect(Set(document.episodes.map(\.id)).count == 2)
    }

    @Test(arguments: [
        #"<!DOCTYPE rss [<!ENTITY x "y">]><rss><channel><title>&x;</title></channel></rss>"#,
        "<rss><channel>",
        "",
    ])
    func unsafeOrBrokenXMLIsRejected(_ xml: String) {
        #expect(throws: PodcastError.invalidXML) { try parse(xml) }
    }

    @Test func webPageIsNotAFeed() {
        #expect(throws: PodcastError.notAFeed) { try parse("<html><body>Hi</body></html>") }
    }

    @Test(arguments: [
        ("Mon, 02 Jun 2025 10:00:00 GMT", 1_748_858_400.0),
        ("Torek, 3 Jun 2025 08:00 +0000", 1_748_937_600.0),
        ("2025-06-03T08:00:00.250Z", 1_748_937_600.25),
        ("2025-06-03", 1_748_908_800.0),
    ])
    func dates(_ text: String, _ timestamp: Double) throws {
        let date = try #require(PodcastDateParser().date(text))
        #expect(abs(date.timeIntervalSince1970 - timestamp) < 0.01)
    }

    @Test(arguments: [("90", 90.0), ("02:30", 150), ("1:00:01", 3601)])
    func durations(_ text: String, _ seconds: Double) {
        #expect(PodcastFeedParser.seconds(text) == seconds)
    }

    @Test(arguments: ["", "abc", "1:x", "-5", "0"])
    func invalidDurations(_ text: String) {
        #expect(PodcastFeedParser.seconds(text) == nil)
    }

    @Test func notesKeepLinksAndDropScripts() {
        let text = PodcastHTML.plainText(#"<p>Več <a href="https://example.com/x">tukaj</a>.</p><script>bad()</script>5 &lt; 6 &#269;"#)
        #expect(text == "Več tukaj (https://example.com/x).\n\n5 < 6 č")
    }
}
