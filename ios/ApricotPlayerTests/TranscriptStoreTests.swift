import Foundation
import Testing
@testable import ApricotPlayer

struct TranscriptStoreTests {
    @Test func aBadImportKeepsTheSavedTranscript() async throws {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = TranscriptStore(directory: folder.appending(path: "store"))
        let good = folder.appending(path: "good.srt")
        let bad = folder.appending(path: "bad.srt")
        try Data("00:01.000 --> 00:02.000\nPravi".utf8).write(to: good)
        try Data("Ni podnapis".utf8).write(to: bad)

        _ = try await store.importFile(good, trackID: "a/b?č")
        await #expect(throws: AudioToolError.invalidTranscript) { try await store.importFile(bad, trackID: "a/b?č") }

        #expect(try await store.load(trackID: "a/b?č", localFile: nil)?.map(\.text) == ["Pravi"])
        #expect(try await store.load(trackID: "drug", localFile: nil) == nil)
        let a = Track(title: "Enako", url: good, id: "a/b?č")
        let b = Track(title: "Enako", url: bad, id: "drug")
        let hits = try await store.search("PRAVI", tracks: [b, a, a])
        #expect(hits.map(\.track.id) == [a.id])
        #expect(hits.first?.cue.start == 1)
        // A subtitle file beside the audio is used when nothing was imported.
        #expect(try await store.load(trackID: "drug", localFile: folder.appending(path: "good.mp3"))?.count == 1)
    }
}
