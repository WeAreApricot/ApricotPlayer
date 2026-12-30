import Foundation
import Testing
@testable import ApricotPlayer

struct DownloadRulesTests {
    @Test(arguments: [
        "https://www.youtube.com/watch?v=1", "https://youtu.be/1", "https://r1.googlevideo.com/a.mp4",
        "https://open.spotify.com/episode/1", "spotify:episode:1", "ftp://example.com/a.mp3", "http://feeds.example.com/a", "app://a/b"
    ])
    func unsupportedAddressIsRejected(_ address: String) throws {
        #expect(DownloadPolicy.permits(try #require(URL(string: address))) == false)
    }

    @Test(arguments: ["https://example.com/a.mp3", "https://notyoutube.com/a.mp3"])
    func ordinaryAddressIsPermitted(_ address: String) throws {
        #expect(DownloadPolicy.permits(try #require(URL(string: address))))
    }

    @Test(arguments: [Track.Kind.radio, .iptv, .file, .audioVault])
    func onlyDirectAndEpisodesAreAccepted(_ kind: Track.Kind) throws {
        let track = Track(title: "", url: try #require(URL(string: "https://example.com/a.mp3")), kind: kind)
        #expect(throws: DownloadFailure.self) { try DownloadPolicy.medium(for: track) }
    }

    @Test(arguments: [
        ("<!DOCTYPE html>", DownloadFileType.notMedia), ("\n {\"error\": 1}", .notMedia), ("", .notMedia),
        ("#EXTM3U\n#EXT-X-VERSION:3", .hlsPlaylist), ("#EXTM3U\na.mp3", .notMedia),
        ("ID3", .media(fileExtension: "mp3")), ("0000ftypM4A ", .media(fileExtension: "m4a")),
        ("RIFF0000WAVE", .media(fileExtension: "wav"))
    ])
    func contentIsRecognised(_ text: String, _ expected: DownloadFileType) {
        #expect(DownloadFileType(header: Data(text.utf8), mimeType: "audio/mpeg") == expected)
    }

    @Test func containerPrefixDoesNotAffectAssetPath() {
        let home = URL(filePath: "/var/mobile/Containers/Data/Application/A")
        let asset = URL(filePath: "/private/var/mobile/Containers/Data/Application/A/Library/x.movpkg")
        #expect(DownloadFiles.homeRelativePath(of: asset, home: home) == "Library/x.movpkg")
        #expect(DownloadFiles.homeRelativePath(of: URL(filePath: "/tmp/x"), home: home) == nil)
    }

    @Test func fullDiskIsRecognisedBelowNetworkError() {
        let disk = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let error = NSError(domain: NSURLErrorDomain, code: NSURLErrorCannotWriteToFile, userInfo: [NSUnderlyingErrorKey: disk])
        #expect(DownloadFailure(error) == .insufficientSpace)
    }

    @Test func focusMovesToNearestRemainingRow() {
        let ids = [UUID(), UUID(), UUID()]
        #expect(DownloadFocus.afterRemoving([ids[1]], from: ids) == .row(ids[2]))
        #expect(DownloadFocus.afterRemoving([ids[2]], from: ids) == .row(ids[1]))
        #expect(DownloadFocus.afterRemoving(Set(ids), from: ids) == .empty)
    }
}
