import Foundation
import Testing
@testable import ApricotPlayer

struct PlaylistFileTests {
    private let documents = URL(filePath: "/app/Documents", directoryHint: .isDirectory)

    private func parse(_ text: String, _ fileExtension: String) throws -> PlaylistFile {
        try PlaylistFileParser.parse(Data(text.utf8), fileExtension: fileExtension)
    }

    private func resolver(known: [Track] = [], files: Set<String> = []) -> PlaylistEntryResolver {
        PlaylistEntryResolver(known: known, folder: documents.appending(path: "Lists"), documents: documents) {
            files.contains($0.standardizedFileURL.path(percentEncoded: false))
        }
    }

    // MARK: Reading

    @Test func m3uKeepsTitlesDurationsAndLiteralFileNames() throws {
        let file = try parse("#EXTM3U\r\n#PLAYLIST:Pot\r\n#EXTINF:61 a=\"b\",Prva, druga\r\n100% #1.mp3\r\nhttps://example.com/b.mp3\r\n", "M3U8")
        #expect(file.title == "Pot")
        #expect(file.entries.map(\.location) == ["100% #1.mp3", "https://example.com/b.mp3"])
        #expect(file.entries.map(\.title) == ["Prva, druga", ""])
        #expect(file.entries.map(\.duration) == [61, nil])
    }

    @Test func anHLSStreamIsNotAPlaylist() {
        #expect(throws: PlaylistFileError.stream) { try parse("#EXTM3U\n#EXT-X-TARGETDURATION:6\na.ts", "m3u8") }
    }

    @Test func plsFollowsTheNumbersNotTheLines() throws {
        let file = try parse("[playlist]\nTitle2=B\nFile10=c.mp3\nFile2=b.mp3\nFile1=a.mp3\nLength1=-1\nLength2=30", "pls")
        #expect(file.entries.map(\.location) == ["a.mp3", "b.mp3", "c.mp3"])
        #expect(file.entries.map(\.title) == ["", "B", ""])
        #expect(file.entries.map(\.duration) == [nil, 30, nil])
    }

    @Test func xspfReadsTrackFieldsOnly() throws {
        let file = try parse("""
        <?xml version="1.0"?><playlist xmlns="http://xspf.org/ns/0/"><title>Mix</title><trackList><track>
        <location>My%20Song.flac</location><title>A &amp; B</title><creator>C</creator><duration>2500</duration>
        <extension application="x"><title>wrong</title></extension></track></trackList></playlist>
        """, "xspf")
        let entry = try #require(file.entries.first)
        #expect(file.title == "Mix")
        #expect((entry.location, entry.title, entry.subtitle, entry.duration) == ("My%20Song.flac", "A & B", "C", 2.5))
    }

    @Test func asxIgnoresTheCaseOfTags() throws {
        let file = try parse("<ASX Version=\"3\"><Title>R</Title><Entry><TITLE>One</TITLE><REF HREF=\"https://e.com/1\"/><Ref href=\"https://e.com/2\"/></Entry></ASX>", "asx")
        #expect(file.title == "R")
        #expect(file.entries.map(\.location) == ["https://e.com/1"])
        #expect(file.entries.map(\.title) == ["One"])
    }

    @Test func aCueSheetGivesEachRecordingOnce() throws {
        let file = try parse("PERFORMER \"P\"\nTITLE \"Album\"\nFILE \"a b.flac\" WAVE\nTRACK 01 AUDIO\nTITLE \"One\"\nINDEX 01 00:00:00\nTRACK 02 AUDIO\nINDEX 01 03:00:00", "cue")
        #expect(file.entries == [PlaylistFileEntry(location: "a b.flac", title: "Album", subtitle: "P")])
    }

    @Test func oldAndUnicodeEncodingsAreRead() throws {
        #expect(try PlaylistFileParser.decode(Data([0xE8 - 0x5A, 0x61])) == "Ža")
        #expect(try PlaylistFileParser.decode(Data([0xEF, 0xBB, 0xBF, 0x61])) == "a")
        #expect(try PlaylistFileParser.decode(Data([0xFF, 0xFE, 0x0D, 0x01])) == "č")
    }

    @Test(arguments: ["json", "xspf"])
    func damagedFilesAreRefused(fileExtension: String) {
        #expect(throws: PlaylistFileError.unreadable) { try parse("<x", fileExtension) }
    }

    // MARK: Finding tracks

    @Test func aKnownFileKeepsItsIdentityAcrossInstallations() {
        let known = Track.sample("Pesem")
        let resolver = resolver(known: [known])
        #expect(resolver.track(for: PlaylistFileEntry(location: "Media/Pesem.mp3")) == known)
        #expect(resolver.track(for: PlaylistFileEntry(location: "C:\\Glasba\\pesem.mp3")) == known)
        #expect(resolver.track(for: PlaylistFileEntry(location: "/Users/x/Music/Pesem.mp3")) == known)
        #expect(resolver.track(for: PlaylistFileEntry(location: "Pesem.flac")) == nil)
    }

    @Test func twoFilesWithOneNameAreNotGuessed() {
        var first = Track.sample("1")
        var second = Track.sample("2")
        first.title = "Uvod"
        second.title = "Uvod"
        #expect(resolver(known: [first, second]).track(for: PlaylistFileEntry(location: "x/Uvod.mp3")) == nil)
    }

    @Test func filesOutsideDocumentsAreNotOpened() {
        let resolver = resolver(files: ["/app/secret.mp3", "/etc/a.mp3", "/app/Documents/Lists/ok.mp3"])
        #expect(resolver.track(for: PlaylistFileEntry(location: "../../secret.mp3")) == nil)
        #expect(resolver.track(for: PlaylistFileEntry(location: "/etc/a.mp3")) == nil)
        #expect(resolver.track(for: PlaylistFileEntry(location: "ok.mp3"))?.id == "local:Lists/ok.mp3")
    }

    @Test func percentSignsAreDecodedOnlyInReferences() {
        let resolver = resolver(files: ["/app/Documents/a b.mp3", "/app/Documents/a%20b.mp3"])
        #expect(resolver.track(for: PlaylistFileEntry(location: "a%20b.mp3"))?.title == "a%20b")
        #expect(resolver.track(for: PlaylistFileEntry(location: "a%20b.mp3", isReference: true))?.title == "a b")
    }

    @Test(arguments: [
        "https://user:pass@example.com/a.mp3", "https://www.youtube.com/watch?v=1", "https://open.spotify.com/track/1",
        "spotify:track:1", "rtsp://example.com/a", "apricot-iptv://saved/a/b", "",
    ])
    func addressesThatCannotOrMustNotBeKeptAreSkipped(location: String) {
        #expect(resolver().track(for: PlaylistFileEntry(location: location)) == nil)
    }

    @Test func theReportNamesWhatIsMissingWithoutItsAddress() {
        let file = PlaylistFile(entries: [
            PlaylistFileEntry(location: "https://example.com/a.mp3"), PlaylistFileEntry(location: "Glasba/manjka.mp3"),
            PlaylistFileEntry(location: "https://user:secret@example.com/b"),
        ])
        let result = PlaylistImport.make(file, name: "Pot", resolver: resolver())
        #expect(result.title == "Pot")
        #expect(result.tracks.map(\.title) == ["a.mp3"])
        #expect(result.skipped == ["manjka.mp3", "example.com"])
        #expect(result.report.contains("secret") == false)
    }

    // MARK: Writing

    private var mixed: Playlist {
        Playlist(name: "Pot/1", tracks: [
            .sample("Pesem", author: "Avtor", duration: 61.4),
            Track(title: "Epizoda\n2", url: URL(string: "https://example.com/2.mp3")!, subtitle: "Oddaja", kind: .episode, id: "podcast:f#2"),
            Track(title: "Postaja", url: URL(string: "https://example.com/stream")!, kind: .radio, id: "radio:abc"),
            Track(title: "Kanal", url: URL(string: "https://example.com/user/pass/1")!, kind: .iptv, id: "iptv:s/1"),
            Track(title: "Žeton", url: URL(string: "https://example.com/media?token=secret")!),
            Track(title: "Prijava", url: URL(string: "https://user:secret@example.com/x")!, id: "login"),
            .sample("Pesem", author: "Avtor", duration: 61.4),
        ])
    }

    @Test func m3uLeavesOutPrivateAddresses() throws {
        let export = try PlaylistExport(mixed, as: .m3u8)
        #expect(export.filename == "Pot 1.m3u8")
        #expect(export.skippedCount == 3)
        #expect(String(decoding: export.data, as: UTF8.self) == """
        #EXTM3U
        #PLAYLIST:Pot/1
        #EXTINF:61,Pesem
        Media/Pesem.mp3
        #EXTINF:-1,Epizoda 2
        https://example.com/2.mp3
        #EXTINF:-1,Postaja
        https://example.com/stream
        #EXTINF:61,Pesem
        Media/Pesem.mp3

        """)
    }

    @Test func jsonHasTheDesktopFields() throws {
        let export = try PlaylistExport(mixed, as: .json)
        let object = try #require(JSONSerialization.jsonObject(with: export.data) as? [String: Any])
        let items = try #require(object["items"] as? [[String: Any]])
        #expect(object["version"] as? Int == 1)
        #expect(items.map { $0["source"] as? String } == ["local", "podcast", "direct", "local"])
        #expect(items.map { $0["kind"] as? String } == ["audio", "podcast_episode", "live_stream", "audio"])
        #expect(items[0]["local_path"] as? String == "Media/Pesem.mp3")
        #expect(items[0]["duration_seconds"] as? Double == 61.4)
        #expect(String(decoding: export.data, as: UTF8.self).contains("secret") == false)
    }

    @Test func privateStationMetadataDoesNotLeaveThePhone() throws {
        let file = try parse("""
        {"version":1,"title":"Mix","items":[{"id":"s","source":"direct","kind":"live_stream","title":"Radio",
          "url":"https://example.com/stream","metadata":{"radio_station_id":"https://example.com/a?token=secret"}}]}
        """, "json")
        let result = PlaylistImport.make(file, name: "Mix", resolver: resolver())
        #expect(result.tracks.count == 1)
        let export = try PlaylistExport(Playlist(name: "Mix", tracks: result.tracks), as: .json)
        #expect(!String(decoding: export.data, as: UTF8.self).contains("secret"))
        let roundTrip = try PlaylistFileParser.parse(export.data, fileExtension: "json")
        #expect(PlaylistImport.make(roundTrip, name: "Mix", resolver: resolver()).tracks.first?.kind == .radio)
    }

    @Test func jsonComesBackWithIdentitiesAndRepeats() throws {
        let export = try PlaylistExport(mixed, as: .json)
        let file = try PlaylistFileParser.parse(export.data, fileExtension: "json")
        let result = PlaylistImport.make(file, name: "x", resolver: resolver(known: [mixed.tracks[0]]))
        #expect(result.title == "Pot/1")
        #expect(result.tracks.map(\.id) == ["Pesem", "podcast:f#2", "radio:abc", "Pesem"])
        #expect(result.tracks.map(\.kind) == [.file, .episode, .radio, .file])
    }

    @Test func desktopItemsOfOtherServicesAreReported() throws {
        let file = try parse("""
        {"version": 1, "title": "D", "description": null, "items": [
          {"id": "y", "source": "youtube", "kind": "video", "title": "Video", "url": "https://example.com/v", "metadata": {"views": 3}},
          {"id": "t", "source": "direct", "kind": "live_stream", "title": "TV", "url": "https://example.com/tv", "metadata": {"iptv_channel_id": "1"}},
          {"id": "d", "source": "direct", "kind": "unknown", "title": "Ok", "url": "https://example.com/d", "metadata": {"thumbnail": 5}}
        ]}
        """, "json")
        let result = PlaylistImport.make(file, name: "x", resolver: resolver())
        #expect(result.tracks.map(\.title) == ["Ok"])
        #expect(result.skipped == ["Video", "TV"])
    }

    @Test func aChosenFileIsReadFromDisk() async throws {
        let url = URL.temporaryDirectory.appending(path: "\(UUID().uuidString).m3u")
        defer { try? FileManager.default.removeItem(at: url) }
        try Data("https://example.com/a.mp3".utf8).write(to: url)
        let result = try await PlaylistImport.read(url, known: [])
        #expect(result.tracks.count == 1)
        #expect(result.title == url.deletingPathExtension().lastPathComponent)
    }
}
