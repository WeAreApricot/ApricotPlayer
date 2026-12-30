import Foundation
import Testing
@testable import ApricotPlayer

/// Runs the real URL session delegate, staging and AVFoundation validation.
@MainActor
final class DownloadSessionTests {
    private let root = URL.temporaryDirectory.appending(path: "DownloadSessionTests-\(UUID().uuidString)")

    isolated deinit { try? FileManager.default.removeItem(at: root) }

    private func makeTransport() -> URLSessionDownloadTransport {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.protocolClasses = [DownloadURLProtocol.self]
        return URLSessionDownloadTransport(files: DownloadFiles(root: root), fileConfiguration: configuration)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [
        ("audio", DownloadState.completed), ("missing", .failed(.notFound)), ("page", .failed(.invalidMedia))
    ])
    func responseDeterminesResult(_ path: String, _ expected: DownloadState) async throws {
        let downloads = Downloads(
            files: DownloadFiles(root: root), transport: makeTransport(),
            capacity: { nil }, validate: DownloadValidator.validate, announce: { _ in }
        )
        let track = Track(title: "Test", url: try #require(URL(string: "https://example.com/\(path)")))
        downloads.start(track)
        while downloads.records.first?.state == .downloading { try await Task.sleep(for: .milliseconds(10)) }
        #expect(downloads.records.first?.state == expected)
        #expect((downloads.localURL(for: track) != nil) == (expected == .completed))
    }

    /// CFNetwork ended the app when it received damaged resume data.
    @Test(.timeLimit(.minutes(1))) func damagedResumeDataStartsAgain() async throws {
        let transport = makeTransport()
        let token = UUID()
        transport.start(DownloadRequest(
            token: token, url: try #require(URL(string: "https://example.com/audio")), title: "Test",
            medium: .file, resumeData: Data("junk".utf8)
        ))
        for await event in transport.events {
            if case .progress = event { continue }
            guard case .staged(token, _) = event else {
                Issue.record("Unexpected event: \(event)")
                return
            }
            return
        }
    }
}
