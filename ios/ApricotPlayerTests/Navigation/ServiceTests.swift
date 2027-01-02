import Foundation
import Testing
@testable import ApricotPlayer

struct ServiceTests {
    @Test func externalLinksStayOutOfDirectPlayback() throws {
        let link = try #require(OnlineService.link("https://youtu.be/Abc123-X_YZ?si=unused"))
        #expect(YouTubeLink(link)?.video == "Abc123-X_YZ")
        #expect(OnlineService.link("https://youtube.com.example.org/watch?v=Abc123-X_YZ") == nil)
        #expect(OnlineService.link("https://open.spotify.com/track/1?token=private") == nil)
        #expect(MediaImport.direct(link.absoluteString, name: "") == nil)
    }

    @Test(arguments: [
        ("https://www.youtube.com/watch?v=Abc123-X_YZ&list=PL0123456789", "Abc123-X_YZ", "PL0123456789"),
        ("https://m.youtube.com/shorts/Abc123-X_YZ", "Abc123-X_YZ", nil),
        ("https://www.youtube.com/live/Abc123-X_YZ?feature=share", "Abc123-X_YZ", nil),
        ("https://www.youtube.com/playlist?list=PL0123456789", nil, "PL0123456789"),
    ] as [(String, String?, String?)])
    func youTubeAddressesAreRead(address: String, video: String?, playlist: String?) throws {
        let url = try #require(URL(string: address))
        let link = try #require(YouTubeLink(url))
        #expect(link.video == video)
        #expect(link.playlist == playlist)
    }

    @Test(arguments: [
        "https://www.youtube.com/", "https://www.youtube.com/@channel", "https://youtu.be/short",
        "https://www.youtube.com/watch?v=%22%29alert%281%29", "https://example.com/watch?v=Abc123-X_YZ",
    ])
    func otherAddressesAreNotVideos(address: String) throws {
        let url = try #require(URL(string: address))
        #expect(YouTubeLink(url) == nil)
    }
}
