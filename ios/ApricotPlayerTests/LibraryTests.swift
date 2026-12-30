import Foundation
import Testing
@testable import ApricotPlayer

struct LibraryTests {
    @Test func returnAfterInsertReorderAndDeletion() {
        let target = ReturnTarget(source: 37, order: Array(1...40))
        #expect(target.resolve(in: [99, 38, 37, 36]) == 37)
        #expect(target.resolve(in: [99, 36, 39, 38]) == 38)
        #expect(target.resolve(in: [29, 33, 99]) == 33)
        #expect(target.resolve(in: [99]) == 99)
        #expect(target.resolve(in: []) == nil)
    }

    @Test func rejectsCredentialsAndProviderLinks() {
        #expect(MediaImport.direct("https://test:secret@example.invalid/f", name: "") == nil)
        #expect(MediaImport.direct("https://m.youtube.com/watch?v=test", name: "") == nil)
        #expect(MediaImport.direct("file:///private", name: "") == nil)
        #expect(MediaImport.direct("https://example.invalid/lecture.mp3", name: " ")?.title == "lecture.mp3")
    }

    @MainActor @Test func sameTitleDifferentIDsAndBackwardSeekSurviveRelaunch() throws {
        let file = URL.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let library = Library(file: file)
        let a = try #require(MediaImport.direct("https://a.example/one", name: "Isti naslov"))
        let b = try #require(MediaImport.direct("https://b.example/two", name: a.title))
        library.add([a, b, a])
        library.positions[a.id] = 90
        library.flush()
        library.positions[a.id] = 22
        library.bookmark(b, at: 33)
        library.playlists = [Playlist(name: "Vrsta", tracks: [a, b, a])]
        library.flush()
        let reopened = Library(file: file)
        #expect(reopened.tracks == [a, b])
        #expect(reopened.positions[a.id] == 22)
        #expect(reopened.bookmarks.first?.track.id == b.id)
        #expect(reopened.playlists.first?.tracks == [a, b, a])
    }

    @MainActor @Test func renameKeepsQueueIdentityAndBookmarkName() throws {
        let file = URL.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let library = Library(file: file)
        let track = Track(title: "Prvi", url: file, kind: .file, id: "local:test")
        library.add(track)
        library.bookmarks = [Bookmark(track: track, seconds: 31, name: "Uvod")]
        library.playlists = [Playlist(name: "Vrsta", tracks: [track, track])]
        var queue = PlaybackQueue()
        queue.replace(with: [track], startingAt: 0)
        queue.add(track, next: true)
        let ids = queue.entries.map(\.id)
        library.renameLocal(track, title: "Drugi")
        queue.renameLocal(track, title: "Drugi")
        let reopened = Library(file: file)
        #expect(reopened.bookmarks.first?.name == "Uvod")
        #expect(reopened.bookmarks.first?.track.title == "Drugi")
        #expect(reopened.playlists.first?.tracks.map(\.title) == ["Drugi", "Drugi"])
        #expect(library.latest([track]).map(\.title) == ["Drugi"])
        #expect(queue.entries.map(\.id) == ids)
        #expect(queue.currentEntry?.track.title == "Drugi")
        #expect(queue.entries.last?.isManual == true)
    }

    @MainActor @Test func invalidSnapshotIsNotOverwritten() throws {
        let file = URL.temporaryDirectory.appending(component: UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: file) }
        let bytes = Data("invalid".utf8)
        try bytes.write(to: file)
        let library = Library(file: file)
        #expect(library.message != nil)
        library.flush()
        var imported = PhoneData(library: library)
        imported.favorites = [Track(title: "Novo", url: URL(string: "https://example.invalid/a")!)]
        #expect(throws: SyncError.self) { try imported.write(to: library) }
        #expect(library.favorites.isEmpty)
        #expect(try Data(contentsOf: file) == bytes)
    }
}
