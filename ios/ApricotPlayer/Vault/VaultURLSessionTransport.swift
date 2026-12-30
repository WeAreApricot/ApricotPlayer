import Foundation

struct VaultURLSessionTransport: VaultTransport {
    // A long transfer keeps the only connection of its session busy, so each kind of work has its own.
    private let pages: URLSession
    private let downloads: URLSession
    private let listening: URLSession

    /// - Parameter protocols: Replace the network in tests.
    init(protocols: [AnyClass]? = nil) {
        // Session cookies stay in memory. AudioVault asks download tools to fetch a file with a single connection.
        let configuration = URLSessionConfiguration.ephemeral
        if let protocols { configuration.protocolClasses = protocols }
        configuration.httpMaximumConnectionsPerHost = 1
        configuration.timeoutIntervalForRequest = 60
        configuration.timeoutIntervalForResource = 6 * 60 * 60
        configuration.httpAdditionalHeaders = ["User-Agent": "ApricotPlayer/iOS"]
        pages = URLSession(configuration: configuration, delegate: VaultRedirectPolicy(), delegateQueue: nil)
        downloads = URLSession(configuration: configuration, delegate: VaultRedirectPolicy(), delegateQueue: nil)
        // All use the same cookies, so one sign-in is enough.
        listening = URLSession(configuration: configuration, delegate: VaultRedirectPolicy(), delegateQueue: nil)
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (data, response) = try await pages.data(for: request)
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
            let transfer = Task { [downloads] in
                if let resuming { return try await downloads.download(resumeFrom: resuming, delegate: observer) }
                return try await downloads.download(for: request, delegate: observer)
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
            if let data = (error as? URLError)?.downloadTaskResumeData { throw VaultInterruption(resumeData: data, reason: error, hasAnswer: observer.hasAnswer) }
            throw error
        }
    }

    func stream(for request: URLRequest, isShort: Bool) async throws -> (VaultOpening.Chunks, HTTPURLResponse) {
        try await VaultStreamObserver.open((isShort ? pages : listening).dataTask(with: request))
    }

    func reset() async {
        await pages.reset()
    }
}
