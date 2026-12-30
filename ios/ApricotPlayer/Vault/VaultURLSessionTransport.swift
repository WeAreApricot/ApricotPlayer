import Foundation

struct VaultURLSessionTransport: VaultTransport {
    private let session: URLSession
    /// Listening does not wait for a long download, which keeps the only connection of its session busy.
    private let listening: URLSession

    /// - Parameter protocols: Replace the network in tests.
    init(protocols: [AnyClass]? = nil) {
        // Session cookies stay in memory. AudioVault asks download tools to use a single connection.
        let configuration = URLSessionConfiguration.ephemeral
        if let protocols { configuration.protocolClasses = protocols }
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 6 * 60 * 60
        configuration.httpAdditionalHeaders = ["User-Agent": "ApricotPlayer/iOS"]
        session = URLSession(configuration: configuration, delegate: VaultRedirectPolicy(), delegateQueue: nil)
        // Both use the same cookies, so one sign-in is enough.
        listening = URLSession(configuration: configuration, delegate: VaultRedirectPolicy(), delegateQueue: nil)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await session.data(for: request)
        guard let response = response as? HTTPURLResponse else { throw VaultError.invalidPage }
        return (data, response)
    }

    func download(
        for request: URLRequest,
        resuming: Data?,
        progress: @escaping @Sendable (_ received: Int64, _ expected: Int64) -> Void
    ) async throws -> (URL, HTTPURLResponse) {
        let observer = VaultDownloadObserver(progress: progress)
        do {
            // A separate task, because cancelling the transfer directly would throw away what is already here.
            let transfer = Task { [session] in
                if let resuming { return try await session.download(resumeFrom: resuming, delegate: observer) }
                return try await session.download(for: request, delegate: observer)
            }
            let (file, response) = try await withTaskCancellationHandler {
                try await transfer.value
            } onCancel: {
                observer.interrupt()
            }
            guard let response = response as? HTTPURLResponse else {
                try? FileManager.default.removeItem(at: file)
                throw VaultError.invalidPage
            }
            return (file, response)
        } catch {
            if let failure = observer.failure { throw failure }
            if let data = (error as? URLError)?.downloadTaskResumeData { throw VaultInterruption(resumeData: data, reason: error) }
            throw error
        }
    }

    func stream(for request: URLRequest) async throws -> (VaultOpening.Chunks, HTTPURLResponse) {
        try await VaultStreamObserver.open(listening.dataTask(with: request))
    }

    func reset() async {
        await session.reset()
    }
}
