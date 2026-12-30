import Foundation
import Testing
@testable import ApricotPlayer

struct PlaybackStorageTests {
    @Test func queueReturnsWithSameIdentityAndOldRevisionIsIgnored() async throws {
        let folder = PlaybackFixture.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "queue.json")
        let track = Track(title: "a", url: try #require(URL(string: "https://example.com/a")))
        var queue = PlaybackQueue()
        queue.replace(with: [track, track], startingAt: 1)

        let store = PlaybackSessionStore(fileURL: file)
        try await store.save(queue, revision: 2)
        try await store.save(PlaybackQueue(), revision: 1)
        #expect(PlaybackSessionStore(fileURL: file).load() == queue)
    }

    @Test func unreadableFileIsKept() throws {
        let folder = PlaybackFixture.folder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let file = folder.appending(path: "queue.json")
        let original = Data(#"{"version": 99, "queue": {}}"#.utf8)
        try original.write(to: file)

        #expect(PlaybackSessionStore(fileURL: file).load() == nil)
        let kept = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(kept.count == 1)
        let saved = try Data(contentsOf: #require(kept.first))
        #expect(saved == original)
    }

    @Test func oneUnknownPreferenceDoesNotResetOthers() throws {
        let data = Data(#"{"rate": 1.75, "pitch": "future", "skipBack": 5}"#.utf8)
        let preferences = try JSONDecoder().decode(PlaybackPreferences.self, from: data)
        #expect(preferences.rate == 1.75)
        #expect(preferences.skipBack == 5)
        #expect(preferences.pitch == .speech)
        #expect(preferences.skipForward == PlaybackPreferences().skipForward)
    }
}
