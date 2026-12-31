import Foundation
import Synchronization

/// Loads one answer and stops as soon as it grows over the limit. The first
/// address and every redirect must pass the rule of the source.
final class CappedLoader: NSObject, URLSessionDataDelegate, Sendable {
    private struct State {
        var data = Data()
        var failure: HTTPFailure?
        var redirects = 0
        var continuation: CheckedContinuation<Data, any Error>?
    }

    private let limit: Int
    private let rule: TransportRule
    private let protocols: [AnyClass]
    private let state = Mutex(State())

    /// `protocols` replace the network in tests.
    init(limit: Int, rule: TransportRule, protocols: [AnyClass] = []) {
        self.limit = limit
        self.rule = rule
        self.protocols = protocols
    }

    func load(_ request: URLRequest) async throws -> Data {
        guard let url = request.url, rule.permits(url) else { throw HTTPFailure.insecure }
        let configuration = URLSessionConfiguration.ephemeral
        if !protocols.isEmpty { configuration.protocolClasses = protocols }
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForResource = 180
        let session = URLSession(configuration: configuration, delegate: self, delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let task = session.dataTask(with: request)
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                state.withLock { $0.continuation = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse) async -> URLSession.ResponseDisposition {
        if let status = (response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            // A refused redirect also arrives here and keeps its own reason.
            state.withLock { $0.failure = $0.failure ?? .status(status) }
            return .cancel
        }
        if response.expectedContentLength > Int64(limit) {
            state.withLock { $0.failure = .tooLarge }
            return .cancel
        }
        return .allow
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        let isOverLimit = state.withLock { state in
            guard state.data.count + data.count <= limit else {
                state.failure = .tooLarge
                state.data = Data()
                return true
            }
            state.data.append(data)
            return false
        }
        if isOverLimit { dataTask.cancel() }
    }

    /// A redirect to another server does not take the login along.
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        let count = state.withLock { state in
            state.redirects += 1
            return state.redirects
        }
        guard count <= 5, let target = request.url, let hop = response.url else { return nil }
        guard rule.permitsRedirect(from: hop, to: target) else {
            state.withLock { $0.failure = .insecureRedirect }
            task.cancel()
            return nil
        }
        return RedirectGuard.next(request, after: task.originalRequest)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        let (continuation, result) = state.withLock { state -> (CheckedContinuation<Data, any Error>?, Result<Data, any Error>) in
            defer { state.continuation = nil }
            if let failure = state.failure { return (state.continuation, .failure(failure)) }
            guard let error else { return (state.continuation, .success(state.data)) }
            let isCancelled = (error as? URLError)?.code == .cancelled
            return (state.continuation, .failure(isCancelled ? CancellationError() : HTTPFailure.connection))
        }
        continuation?.resume(with: result)
    }
}
