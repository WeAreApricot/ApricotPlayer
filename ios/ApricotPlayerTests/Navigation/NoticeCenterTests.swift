import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
final class NoticeCenterTests {
    private let url = URL.temporaryDirectory.appending(path: "NoticeCenterTests-\(UUID().uuidString)/notices.json")

    isolated deinit { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }

    private func notice(_ id: String) -> AppNotice {
        AppNotice(id: AppNotice.episodeID(id), kind: .episode, trackID: id, title: id, source: "Oddaja")
    }

    @Test func stateSurvivesRelaunchAndSeenNoticesLeaveTheSystem() {
        var withdrawn: [String] = []
        let center = NoticeCenter(url: url) { withdrawn += $0 }
        center.add([notice("a"), notice("b"), notice("c")])
        center.markRead(episodeID: "b")
        center.remove(AppNotice.episodeID("c"))
        #expect(withdrawn == ["episode:b", "episode:c"])

        let relaunched = NoticeCenter(url: url) { _ in }
        #expect(relaunched.notices.map(\.title) == ["a", "b"])
        #expect(relaunched.unreadCount == 1)
    }

    @Test func repeatedReportReplacesTheOlderOne() {
        let center = NoticeCenter(url: url) { _ in }
        center.add([notice("a"), notice("b")])
        center.markAllRead()
        center.add([notice("b")])
        #expect(center.notices.map(\.title) == ["b", "a"])
        #expect(center.unreadCount == 1)
    }

    @Test func directLinkNeverShowsItsAddress() throws {
        let address = "https://example.com/a.mp3?token=skrito"
        var record = DownloadRecord(track: Track(title: address, url: try #require(URL(string: address))), medium: .file, state: .completed)
        record.completedAt = .now
        let notice = try #require(AppNotice(record))
        let saved = try JSONEncoder().encode(notice)
        #expect(!String(decoding: saved, as: UTF8.self).contains("skrito"))
    }
}
