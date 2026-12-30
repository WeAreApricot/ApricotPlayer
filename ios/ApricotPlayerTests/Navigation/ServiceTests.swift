import CryptoKit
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

    @Test func remoteAcknowledgementIsBoundToOneLocalCommand() throws {
        let bytes = Data(repeating: 3, count: 16)
        let code = bytes.base64EncodedString()
        #expect(DesktopRemote("203.0.113.1:" + code) == nil)
        let remote = try #require(DesktopRemote("192.168.1.5:" + code))
        let command = remote.packet(.pause, step: 10)
        let response = Data(HMAC<SHA256>.authenticationCode(for: Data("OK ".utf8) + command, using: SymmetricKey(data: bytes)))
        #expect(remote.accepts(response, for: command))
        #expect(remote.accepts(response, for: remote.packet(.pause, step: 10)) == false)
    }
}
