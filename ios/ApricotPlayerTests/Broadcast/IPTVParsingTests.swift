import Foundation
import Testing
@testable import ApricotPlayer

struct IPTVParsingTests {
    private func list(_ text: String, base: URL? = nil) throws -> [IPTVChannel] {
        try M3UParser.parse(Data(text.utf8), base: base)
    }

    @Test func quotedCommasAndRelativeAddresses() throws {
        let text = "#EXTM3U\r\n#EXTINF:-1 tvg-id=\"channel\" tvg-chno=7 group-title=\"News, local\",News One, HD\r\nstreams/live.m3u8|User-Agent=x\r\n"
        let channel = try #require(try list(text, base: URL(string: "https://example.test/list.m3u")).first)
        #expect(channel.group == "News, local")
        #expect(channel.name == "News One, HD")
        #expect(channel.number == "7")
        #expect(channel.guideID == "channel")
        #expect(PlaylistLink(channel.link) == PlaylistLink(url: try #require(URL(string: "https://example.test/streams/live.m3u8")), userAgent: "x"))
    }

    @Test func playerOptionsBelongToOneChannel() throws {
        let text = "#EXTM3U\n#EXTINF:-1,Ena\n#EXTVLCOPT:http-user-agent=Ena/1.0 (TV|x)\nhttp://a.test/1.m3u8\n#EXTINF:-1 user-agent=\"Dva\",Dva\nhttp://a.test/2.m3u8\n#EXTINF:-1,Tri\nhttp://a.test/3.m3u8\n"
        let links = try list(text).map { try #require(PlaylistLink($0.link)) }
        #expect(links.map(\.userAgent) == ["Ena/1.0 (TV|x)", "Dva", nil])
        #expect(links.map { $0.url.lastPathComponent } == ["1.m3u8", "2.m3u8", "3.m3u8"])
    }

    @Test func idsDoNotDependOnRows() throws {
        let news = "#EXTINF:-1 tvg-id=\"news.de\",News\nhttp://a.test/1\n#EXTINF:-1,Music\nhttp://a.test/2\n"
        let before = try list("#EXTM3U\n" + news)
        let after = try list("#EXTM3U\n#EXTINF:-1,Sport\nhttp://a.test/0\n" + news + "#EXTINF:-1,Music\nhttp://a.test/3\n")
        #expect(before.map(\.id) == Array(after.map(\.id)[1...2]))
        #expect(Set(after.map(\.id)).count == after.count)
    }

    @Test func anAddressIsNeverShownAsAName() throws {
        let channels = try list("#EXTM3U\nhttp://a.test/live/USER/SECRET/1.ts\n#EXTINF:-1,http://a.test/live/USER/SECRET/2.ts\nhttp://a.test/2\n")
        for channel in channels {
            #expect(!channel.name.contains("SECRET"))
            #expect(!channel.id.contains("SECRET"))
        }
    }

    @Test func aStreamIsNotAChannelList() {
        #expect(throws: IPTVError.hlsStream) { try list("#EXTM3U\n#EXT-X-TARGETDURATION:10\npart.ts") }
        #expect(throws: IPTVError.noChannels) { try list("<html></html>") }
    }

    @Test func olderEncodingsAreRead() throws {
        let text = "#EXTM3U\n#EXTINF:-1,Köln\nhttp://a.test/1\n"
        for encoding in [String.Encoding.windowsCP1252, .utf16] {
            let data = try #require(text.data(using: encoding))
            #expect(try M3UParser.parse(data, base: nil).first?.name == "Köln")
        }
    }

    private static let guide = """
        <tv><programme channel="one" start="20261113090000 +0100" stop="20261113100000 +0100"><title>Jutro &amp; dan</title><desc>Novice</desc></programme>
        <programme channel="one" start="20261113100000 +0100"><title lang="sl">Naslednja</title><title lang="en">Next</title></programme>
        <programme channel="one" start="202611131000 +0000" stop="20261113120000"><title>Tretja</title></programme>
        <programme channel="other" start="20261113090000 +0100" stop="20261113100000 +0100"><title>Tuja</title></programme></tv>
        """

    @Test func programmesUseTheZoneAndEndWhereTheNextBegins() throws {
        let nine = try #require(XMLTVParser.date("20261113080000 +0000"))
        #expect(nine == (try Date("2026-11-13T08:00:00Z", strategy: .iso8601)))
        let guide = try XMLTVParser.parse(Data(Self.guide.utf8), wanted: ["one"], around: nine)
        #expect(guide.programmes.keys.sorted() == ["one"])
        let first = guide.nowNext("one", at: nine)
        #expect(first.now?.title == "Jutro & dan")
        #expect(first.now?.details == "Novice")
        #expect(first.next?.title == "Naslednja")
        let second = guide.nowNext("one", at: nine.addingTimeInterval(3600))
        #expect(second.now?.title == "Naslednja")
        #expect(second.now?.end == nine.addingTimeInterval(7200))
    }

    @Test(arguments: [("20240229000000 -0530", "2024-02-29T05:30:00Z"), ("20251231235959 +0000", "2025-12-31T23:59:59Z"), ("20270301000000", "2027-03-01T00:00:00Z")])
    func calendarBoundaries(value: String, expected: String) throws {
        #expect(XMLTVParser.date(value) == (try Date(expected, strategy: .iso8601)))
    }

    @Test func packedGuides() throws {
        let packed = try #require(Data(base64Encoded: "H4sIAAAAAAAC/7MpKbOzKSjKTy9KzM1NVUjOSMzLS82xVcrPS1VSKC5JLCqxVTIyMDIzNDQ0NrA0AAIFbQNDAwOQZH4BQs7QAEnOzqYksyQn1c6rtKQo30YfwrHRh1sDZAOtBQDc9nbjewAAAA=="))
        let nine = try #require(XMLTVParser.date("20261113080000 +0000"))
        #expect(try XMLTVParser.parse(packed, wanted: ["one"], around: nine).nowNext("one", at: nine).now?.title == "Jutro")
        #expect(throws: IPTVError.guideInvalid) { try XMLTVParser.parse(packed.dropLast(20), wanted: ["one"], around: nine) }
        #expect(throws: IPTVError.guideTooLarge) { try Gunzip.unpack(packed, limit: 20) }
    }

    @Test func aPageIsNotAGuide() {
        #expect(throws: IPTVError.guideInvalid) { try XMLTVParser.parse(Data("<html><body/></html>".utf8), wanted: []) }
        #expect(throws: IPTVError.guideInvalid) { try XMLTVParser.parse(Data("<tv><programme".utf8), wanted: []) }
    }

    @Test(arguments: [
        "https://user:pass@example.invalid/list.m3u", "https://example.invalid/get.php?username=u&password=p",
        "https://example.invalid/live/USER/PASS/123.ts", "https://cdn.example.invalid/stream.m3u8?token=abc",
    ])
    func addressesWithALoginArePrivate(address: String) throws {
        #expect(try #require(URL.web(address)).carriesLogin)
    }

    @Test(arguments: ["https://example.invalid/free/news.m3u8", "https://example.invalid/live/news.m3u8"])
    func openAddressesAreNotPrivate(address: String) throws {
        #expect(!(try #require(URL.web(address)).carriesLogin))
    }
}
