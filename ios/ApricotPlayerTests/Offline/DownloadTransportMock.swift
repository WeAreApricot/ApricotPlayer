import Foundation
@testable import ApricotPlayer

@MainActor
final class DownloadTransportMock: DownloadTransport {
    let events: AsyncStream<DownloadEvent>
    let continuation: AsyncStream<DownloadEvent>.Continuation
    var started: [DownloadRequest] = []
    var cancelled: [UUID] = []
    var active: Set<UUID> = []
    var resumeData: Data?

    init() { (events, continuation) = AsyncStream.makeStream() }

    func answerLogins(with source: @escaping DownloadLoginSource) {}
    func start(_ request: DownloadRequest) { started.append(request) }

    func cancel(_ token: UUID) async -> Data? {
        cancelled.append(token)
        return resumeData
    }

    func activeTokens(includingHLS: Bool) async -> Set<UUID> { active }
    func reconnect(identifier: String) -> Bool { identifier == "known" }
}
