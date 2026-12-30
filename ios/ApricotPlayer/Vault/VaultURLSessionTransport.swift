import Foundation

struct VaultURLSessionTransport: VaultTransport {
    private let session: URLSession

    init() {
        // Session cookies stay in memory. AudioVault asks download tools to use a single connection.
        let configuration = URLSessionConfiguration.ephemeral
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 6 * 60 * 60
        configuration.httpAdditionalHeaders = ["User-Agent": "ApricotPlayer/iOS"]
        session = URLSession(configuration: configuration, delegate: VaultRedirectPolicy(), delegateQueue: nil)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw VaultError.invalidPage }
        return (data, response)
    }

    func download(
        for request: URLRequest,
        progress: @escaping @Sendable (_ received: Int64, _ expected: Int64) -> Void
    ) async throws -> (URL, HTTPURLResponse) {
        let observer = VaultDownloadObserver(progress: progress)
        do {
            let (file, response) = try await session.download(for: request, delegate: observer)
            guard let response = response as? HTTPURLResponse else {
                try? FileManager.default.removeItem(at: file)
                throw VaultError.invalidPage
            }
            return (file, response)
        } catch {
            throw observer.failure ?? error
        }
    }

    func reset() async {
        await session.reset()
    }
}
