import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
final class DownloadsTests {
    private let root = URL.temporaryDirectory.appending(path: "DownloadsTests-\(UUID().uuidString)")
    private let transport = DownloadTransportMock()
    private let episode = Track(title: "Epizoda", url: URL(filePath: "/"), kind: .episode, id: "episode")
        .with(address: "https://example.com/1.mp3")
    private var files: DownloadFiles { DownloadFiles(root: root) }

    isolated deinit { try? FileManager.default.removeItem(at: root) }

    private func makeDownloads(
        capacity: Int64? = 10_000_000_000, validation: DownloadValidation = .playable(byteCount: 5)
    ) -> Downloads {
        Downloads(
            files: files, transport: transport, capacity: { capacity },
            validate: { _, _ in validation }, announce: { _ in }
        )
    }

    private func stage(_ token: UUID) throws -> URL {
        let source = root.appending(path: "incoming-\(token)")
        try Data("ID3 test".utf8).write(to: source)
        return try files.stage(source, token: token, mimeType: nil, source: nil)
    }

    private func complete(_ track: Track, in downloads: Downloads) async throws {
        downloads.start(track)
        let token = try #require(transport.started.last?.token)
        await downloads.handle(.staged(token: token, try stage(token)))
    }

    @Test func completedDownloadSurvivesRelaunch() async throws {
        let downloads = makeDownloads()
        downloads.start(episode)
        #expect(downloads.items.isEmpty)
        #expect(downloads.localURL(for: episode) == nil)
        let token = try #require(transport.started.first?.token)
        await downloads.handle(.staged(token: token, try stage(token)))

        let relaunched = makeDownloads()
        #expect(relaunched.items == [episode])
        let local = try #require(relaunched.localURL(for: episode))
        #expect(try Data(contentsOf: local) == Data("ID3 test".utf8))
    }

    @Test func repeatedStartAndReportKeepOneFile() async throws {
        let downloads = makeDownloads()
        downloads.start(episode)
        downloads.start(episode)
        #expect(transport.started.count == 1)
        let token = try #require(transport.started.first?.token)
        let url = try stage(token)
        await downloads.handle(.staged(token: token, url))
        await downloads.handle(.staged(token: token, url))
        downloads.start(episode)
        #expect(transport.started.count == 1)
        #expect(downloads.localURL(for: episode) != nil)
    }

    @Test func rejectedAddressIsNotSaved() {
        let downloads = makeDownloads()
        downloads.start(Track(title: "TV", url: URL(filePath: "/"), kind: .iptv).with(address: "https://user:pass@example.com/a"))
        #expect(downloads.records.isEmpty)
        #expect(downloads.message != nil)
        #expect(files.load() == .records([]))
    }

    @Test func cancelKeepsResumeDataForOneRetry() async throws {
        let downloads = makeDownloads()
        transport.resumeData = Data("resume".utf8)
        downloads.start(episode)
        let id = try #require(downloads.records.first?.id)
        let first = try #require(transport.started.first?.token)
        await downloads.cancel(id)
        #expect(transport.cancelled == [first])
        #expect(downloads.records.first?.state == .cancelled)

        downloads.retry(id)
        #expect(transport.started.last?.resumeData == Data("resume".utf8))
        // A late report of the cancelled attempt must not affect the new one.
        await downloads.handle(.failed(token: first, .interrupted, resumeData: nil))
        #expect(downloads.records.first?.state == .downloading)
        #expect(files.takeResumeData(for: id) == nil)
    }

    @Test func newAddressDiscardsResumeData() async throws {
        let downloads = makeDownloads()
        transport.resumeData = Data("resume".utf8)
        downloads.start(episode)
        await downloads.cancel(try #require(downloads.records.first?.id))
        downloads.start(episode.with(address: "https://example.com/new.mp3"))
        #expect(transport.started.last?.resumeData == nil)
        #expect(transport.started.last?.url.lastPathComponent == "new.mp3")
    }

    @Test func removalDeletesFileAndEntry() async throws {
        let downloads = makeDownloads()
        try await complete(episode, in: downloads)
        let local = try #require(downloads.localURL(for: episode))
        downloads.remove(try #require(downloads.records.first?.id))
        #expect(downloads.records.isEmpty)
        #expect(FileManager.default.fileExists(atPath: local.path) == false)
        #expect(files.load() == .records([]))
    }

    @Test func fileFinishedWithoutAppIsRecovered() async throws {
        let first = makeDownloads()
        first.start(episode)
        let token = try #require(transport.started.first?.token)
        _ = try stage(token)
        let relaunched = makeDownloads()
        await relaunched.reconcile()
        #expect(relaunched.items == [episode])
    }

    @Test func lostTransferCanStillReportCompletion() async throws {
        let first = makeDownloads()
        first.start(episode)
        let token = try #require(transport.started.first?.token)
        let relaunched = makeDownloads()
        await relaunched.reconcile()
        #expect(relaunched.records.first?.state == .failed(.interrupted))
        await relaunched.handle(.staged(token: token, try stage(token)))
        #expect(relaunched.items == [episode])
    }

    @Test func runningTransferContinuesAfterRelaunch() async throws {
        let first = makeDownloads()
        first.start(episode)
        let token = try #require(transport.started.first?.token)
        let unknown = UUID()
        transport.active = [token, unknown]
        let relaunched = makeDownloads()
        await relaunched.reconcile()
        #expect(relaunched.records.first?.state == .downloading)
        #expect(transport.cancelled.contains(token) == false)
        #expect(transport.cancelled.contains(unknown))
    }

    @Test func lackOfSpacePreventsStart() {
        let downloads = makeDownloads(capacity: Downloads.reservedCapacity - 1)
        downloads.start(episode)
        #expect(transport.started.isEmpty)
        #expect(downloads.records.first?.state == .failed(.insufficientSpace))
    }

    @Test func knownSizeLargerThanFreeSpaceStopsTransfer() async throws {
        let downloads = makeDownloads(capacity: Downloads.reservedCapacity + 100)
        downloads.start(episode)
        let token = try #require(transport.started.first?.token)
        await downloads.handle(.progress(token: token, DownloadProgress(received: 1, expected: 1_000)))
        #expect(downloads.records.first?.state == .failed(.insufficientSpace))
        #expect(downloads.progress.isEmpty)
    }

    @Test func invalidContentIsDeleted() async throws {
        let downloads = makeDownloads(validation: .invalid)
        try await complete(episode, in: downloads)
        let token = try #require(transport.started.first?.token)
        #expect(downloads.records.first?.state == .failed(.invalidMedia))
        #expect(files.stagedFile(for: token) == nil)
    }

    @Test func hlsNeedsConfirmation() throws {
        let downloads = makeDownloads()
        downloads.start(episode.with(address: "https://example.com/live.m3u8"))
        #expect(transport.started.isEmpty)
        let record = try #require(downloads.records.first)
        #expect(record.state == .awaitingAuthorization)
        downloads.retry(record.id)
        #expect(transport.started.isEmpty)
        downloads.authorizeHLS(record.id)
        #expect(transport.started.first?.medium == .hls)
    }

    @Test func hiddenHLSPlaylistNeedsConfirmation() async throws {
        let downloads = makeDownloads(validation: .hlsPlaylist)
        try await complete(episode, in: downloads)
        #expect(downloads.records.first?.state == .awaitingAuthorization)
        #expect(downloads.records.first?.medium == .hls)
    }

    @Test func missingFileNeedsAttention() async throws {
        let downloads = makeDownloads()
        try await complete(episode, in: downloads)
        try FileManager.default.removeItem(at: try #require(downloads.localURL(for: episode)))
        downloads.refresh()
        #expect(downloads.items.isEmpty)
        #expect(downloads.records.first?.state == .failed(.missingFile))
    }

    @Test func damagedListKeepsMedia() async throws {
        let downloads = makeDownloads()
        try await complete(episode, in: downloads)
        let local = try #require(downloads.localURL(for: episode))
        try Data("{".utf8).write(to: root.appending(path: "records.json"))
        let relaunched = makeDownloads()
        await relaunched.reconcile()
        #expect(relaunched.records.isEmpty)
        #expect(relaunched.message != nil)
        #expect(FileManager.default.fileExists(atPath: local.path))
    }

    @Test func backgroundCompletionWaitsForEvents() async {
        let downloads = makeDownloads()
        await confirmation(expectedCount: 1) { confirm in
            downloads.handleBackgroundEvents(identifier: "known") { confirm() }
            await downloads.handle(.backgroundEventsFinished(identifier: "known"))
            await downloads.handle(.backgroundEventsFinished(identifier: "other"))
        }
    }
}
