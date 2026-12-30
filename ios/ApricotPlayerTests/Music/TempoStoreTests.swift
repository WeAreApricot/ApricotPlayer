import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
final class TempoStoreTests {
    private let file = URL.temporaryDirectory.appending(path: "tempo-\(UUID().uuidString).json")
    private let sound = URL.temporaryDirectory.appending(path: "tempo-\(UUID().uuidString).wav")

    deinit {
        try? FileManager.default.removeItem(at: file)
        try? FileManager.default.removeItem(at: sound)
    }

    @Test func aChosenTempoStaysAndTheAddressIsNotWritten() throws {
        let id = "https://user:secret@example.com/song.mp3"
        #expect(TempoStore(file: file).choose(99, for: id))
        let store = TempoStore(file: file)
        #expect(store.tempo(for: id) == SongTempo(bpm: 99))
        #expect(try String(contentsOf: file, encoding: .utf8).contains("example.com") == false)
        #expect(store.choose(nil, for: id))
        #expect(TempoStore(file: file).tempo(for: id) == nil)
    }

    @Test func anUnreadableFileIsNotOverwritten() throws {
        let damaged = Data("[1]".utf8)
        try damaged.write(to: file)
        let store = TempoStore(file: file)
        #expect(store.choose(99, for: "a") == false)
        #expect(store.tempo(for: "a") == nil)
        #expect(try Data(contentsOf: file) == damaged)
    }

    @Test func aMeasuredFileIsNotMeasuredAgainUntilItChanges() async throws {
        try ClickTrack.write(ClickTrack.samples(bpm: 128, seconds: 40), to: sound)
        let library = Library(file: file.appendingPathExtension("library"))
        let track = Track(title: "Song", url: sound, kind: .file)
        let source = try #require(TempoSource(track, library: library))
        let store = TempoStore(file: file)
        #expect(store.needsMeasuring(source))
        await store.measure([source]) { LocalFile(url: $0.url) }
        #expect(TempoRules.isSame(try #require(store.tempo(for: track.id)).bpm, 128))
        #expect(store.needsMeasuring(source) == false)
        try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: sound.path)
        #expect(store.needsMeasuring(source))
    }

    @Test func aFileThatCannotBeOpenedIsTriedAgain() async throws {
        try ClickTrack.write(ClickTrack.samples(bpm: 128, seconds: 1), to: sound)
        let library = Library(file: file.appendingPathExtension("library"))
        let source = try #require(TempoSource(Track(title: "Song", url: sound, kind: .file), library: library))
        let store = TempoStore(file: file)
        await store.measure([source]) { _ in throw CocoaError(.fileReadNoPermission) }
        #expect(store.needsMeasuring(source))
    }
}
