import Foundation
import Synchronization
import Testing
@testable import ApricotPlayer

final class LyricsTests {
    private let folder = PlaybackFixture.folder()

    deinit { try? FileManager.default.removeItem(at: folder) }

    @Test func timedLinesAreOrderedAndShifted() {
        let lines = LyricsParser.parse("[ar:Ana]\n[offset:500]\n[00:10.50][01:00]Refren\n[00:05.00]<00:05.10>Prva <00:05.50>vrstica\n[00:07.00]\n")
        #expect(lines.map(\.text) == ["Prva vrstica", "Refren", "Refren"])
        #expect(lines.map(\.seconds) == [4.5, 10, 59.5])
        #expect(LyricsParser.current(at: 4, in: lines) == nil)
        #expect(LyricsParser.current(at: 12, in: lines)?.id == 1)
    }

    @Test func plainTextHasNoTimes() {
        let lines = LyricsParser.parse("Prva\n\n[Refren]\nDruga")
        #expect(lines.map(\.text) == ["Prva", "[Refren]", "Druga"])
        #expect(lines.allSatisfy { $0.seconds == nil })
    }

    @Test func aServerOrFolderNameIsNeverSuggested() async {
        let link = Track(title: "Ana - Pesem (Official Video)", url: URL(filePath: "/a"), subtitle: "private.example.com")
        #expect(await LyricsQuery.suggested(for: link, file: nil) == LyricsQuery(title: "Pesem", artist: "Ana"))
        let file = FolderLocation(source: UUID(), path: "Zasebno/Pesem.mp3").track
        #expect(await LyricsQuery.suggested(for: file, file: nil).artist.isEmpty)
    }

    @Test func onlyTheShownFactsAreSent() async throws {
        let sent = Mutex<URL?>(nil)
        let client = LyricsClient(http: BroadcastHTTP { request, _, _ in
            sent.withLock { $0 = request.url }
            return Data(#"{"syncedLyrics":null,"plainLyrics":"Prva"}"#.utf8)
        })
        let lyrics = try await client.lyrics(for: LyricsQuery(title: "A+B & C", artist: "Ana", duration: 181.7))
        #expect(lyrics == Lyrics(text: "Prva", source: .online))
        #expect(sent.withLock { $0?.absoluteString } == "https://lrclib.net/api/get?track_name=A%2BB%20%26%20C&artist_name=Ana&duration=181")
    }

    @Test(arguments: [(404, LyricsError.notFound), (500, .unavailable)])
    func failuresAreExplained(status: Int, expected: LyricsError) async {
        let client = LyricsClient(http: BroadcastHTTP { _, _, _ in throw HTTPFailure.status(status) })
        await #expect(throws: expected) { try await client.lyrics(for: LyricsQuery(title: "A")) }
    }

    @Test func savedLyricsCountBeforeTheFileAndASongOfAnAlbumFileHasNone() async throws {
        let store = LyricsStore(directory: folder.appending(path: "Lyrics"))
        let sound = folder.appending(path: "song.wav")
        try ClickTrack.write(ClickTrack.samples(bpm: 100, seconds: 1), to: sound)
        try Data("[00:01]Ob datoteki".utf8).write(to: folder.appending(path: "song.lrc"))
        let file = LocalFile(url: sound)
        #expect(await store.load(trackID: "a", file: file)?.source == .sidecar)
        #expect(await store.load(trackID: "a", file: LocalFile(url: sound, segment: MediaSegment(start: 0))) == nil)
        try store.save(Lyrics(text: "S spleta", source: .online), trackID: "a")
        #expect(await store.load(trackID: "a", file: file)?.source == .online)
        try store.remove(trackID: "a")
        #expect(await store.load(trackID: "a", file: file)?.source == .sidecar)
    }

    @Test func aWrongFileDoesNotReplaceLyrics() async throws {
        let store = LyricsStore(directory: folder.appending(path: "Lyrics"))
        try store.save(Lyrics(text: "Dobro", source: .imported), trackID: "a")
        let empty = folder.appending(path: "empty.lrc")
        try Data("[ar:Ana]\n".utf8).write(to: empty)
        await #expect(throws: LyricsError.empty) { try await store.importFile(empty, trackID: "a") }
        #expect(await store.load(trackID: "a", file: nil)?.text == "Dobro")
    }
}
