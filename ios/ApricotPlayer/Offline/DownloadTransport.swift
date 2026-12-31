import Foundation

typealias DownloadLoginSource = @MainActor @Sendable (UUID) async -> (login: PodcastLogin, origin: URL)?

@MainActor
protocol DownloadTransport: AnyObject {
    /// Has a single consumer, `Downloads`.
    var events: AsyncStream<DownloadEvent> { get }

    /// Where a transfer finds the login of a private feed when its server asks for one.
    func answerLogins(with source: @escaping DownloadLoginSource)
    func start(_ request: DownloadRequest)
    /// Returns data for continuing later, when the server supports it.
    func cancel(_ token: UUID) async -> Data?
    func activeTokens(includingHLS: Bool) async -> Set<UUID>
    /// Reconnects to a background session. Returns `false` when the session belongs to someone else.
    func reconnect(identifier: String) -> Bool
}
