import Foundation
import Testing
@testable import ApricotPlayer

struct ServiceTests {
    @Test func externalLinksStayOutOfDirectPlayback() throws {
        let link = try #require(OnlineService.link("https://youtu.be/Abc123-X_YZ?si=unused"))
        let embed = try #require(OnlineService.embed(link))
        #expect(embed.host() == "www.youtube-nocookie.com")
        #expect(embed.path() == "/embed/Abc123-X_YZ")
        #expect(embed.query()?.contains("unused") == false)
        #expect(OnlineService.link("https://youtube.com.example.org/watch?v=Abc123-X_YZ") == nil)
        #expect(OnlineService.link("https://open.spotify.com/track/1?token=private") == nil)
        #expect(MediaImport.direct(link.absoluteString, name: "") == nil)
    }
}
