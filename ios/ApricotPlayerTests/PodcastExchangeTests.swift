import Foundation
import Testing
@testable import ApricotPlayer

struct PodcastExchangeTests {
    @Test func opmlRoundTripKeepsCategoryAndSpecialCharacters() async throws {
        var feed = PodcastFeed(url: URL(string: "https://example.com/feed?a=1&b=2")!, title: "A \"B\" & <C>", category: "Novice")
        feed.siteURL = URL(string: "https://example.com/")
        let data = try await PodcastExchange.encode([feed], as: .opml)
        let restored = try #require(try await PodcastExchange.decode(data).first)
        #expect(restored.url == feed.url)
        #expect(restored.title == feed.title)
        #expect(restored.category == "Novice")
    }

    @Test func opmlUsesFoldersAndIgnoresDuplicatesAndUnsafeAddresses() throws {
        let feeds = try PodcastOPML.parse(Data("""
        <opml version="1.0"><body><outline text="Mapa"><outline text="Ena" xmlUrl="http://example.com/one"/></outline>
        <outline text="Ena znova" xmlUrl="https://EXAMPLE.com/one/"/><outline text="Datoteka" xmlUrl="file:///etc/passwd"/>
        <outline text="Geslo" xmlUrl="https://user:pass@example.com/two"/></body></opml>
        """.utf8))
        #expect(feeds.map(\.title) == ["Ena"])
        #expect(feeds.first?.category == "Mapa")
    }

    @Test func desktopArchiveRoundTripKeepsUnknownFieldsAndListeningState() async throws {
        let source = Data("""
        [{"title":"Arhiv","url":"https://podcast.example/feed.xml","site_url":"https://podcast.example","items_complete":true,
        "speed_preset":1.25,"last_checked":12.5,"created_at":3.0,"future":{"kept":[1,null]},
        "items":[{"title":"Epizoda","url":"https://media.example/e.mp3","webpage_url":"https://podcast.example/e","kind":"rss_item",
        "channel":"Arhiv","guid":"g","played":true,"played_at":20,"play_count":2,"chapters":[{"title":"Uvod","start_time":0}]}]}]
        """.utf8)
        let feeds = try await PodcastExchange.decode(source)
        #expect(feeds.first?.episodes.first?.isPlayed == true)
        let data = try await PodcastExchange.encode(feeds, as: .desktop)
        let object = try #require(try JSONDecoder().decode([[String: PodcastJSONValue]].self, from: data).first)
        #expect(object["speed_preset"]?.number == 1.25)
        #expect(object["items_complete"]?.bool == true)
        #expect(object["future"] == .object(["kept": .array([.int(1), .null])]))
        guard case .array(let items) = object["items"], case .object(let item) = items.first else {
            Issue.record("Episodes are missing")
            return
        }
        #expect(item["play_count"]?.number == 2)
        #expect(item["chapters"] == .array([.object(["title": .string("Uvod"), "start_time": .int(0)])]))
        #expect(try await PodcastExchange.decode(data) == feeds)
    }

    @Test func directoryKeepsRankingAndSkipsPodcastsWithoutFeeds() throws {
        let ranking = Data(#"{"feed":{"entry":[{"id":{"attributes":{"im:id":"2"}}},{"id":{"attributes":{"im:id":"3"}}},{"id":{"attributes":{"im:id":"1"}}}]}}"#.utf8)
        let lookup = Data(#"{"results":[{"collectionId":1,"collectionName":"Prva","feedUrl":"https://e.com/1"},{"collectionId":3,"collectionName":"Brez"},{"collectionId":2,"collectionName":"Druga","feedUrl":"https://e.com/2"}]}"#.utf8)
        let ids = try PodcastDirectoryParser.rankedIDs(ranking)
        #expect(try PodcastDirectoryParser.podcasts(lookup, rankedBy: ids).map(\.title) == ["Druga", "Prva"])
    }

    @Test(arguments: [
        ("example.com/feed", "https://example.com/feed"),
        ("feed://example.com/a", "https://example.com/a"),
        ("feed:https://example.com/a", "https://example.com/a"),
        (" http://example.com/a ", "http://example.com/a"),
    ])
    func typedAddresses(_ input: String, _ expected: String) {
        #expect(PodcastURL.userInput(input)?.absoluteString == expected)
    }

    @Test(arguments: ["", "dve besedi", "file:///a", "https://u:p@example.com", "beseda"])
    func rejectedAddresses(_ input: String) {
        #expect(PodcastURL.userInput(input) == nil)
    }
}
