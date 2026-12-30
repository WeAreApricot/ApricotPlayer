import Foundation
import Synchronization

/// Loads one answer and stops as soon as it grows over the limit.
final class CappedLoader: NSObject, URLSessionDataDelegate, Sendable {
    private struct State {
        var data = Data()
        var failure: HTTPFailure?
        var redirects = 0
        var continuation: CheckedContinuation<Data, any Error>?
    }

    private let limit: Int
    private let state = Mutex(State())

    init(limit: Int) {
        self.limit = limit
    }

    func load(_ request: URLRequest) async throws -> Data {
        let configuration = URLSessionConfiguration.ephemeral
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
            state.withLock { $0.failure = .status(status) }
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
        guard count <= 5, let target = request.url, target.isWebAddress, target.scheme?.lowercased() == "https" else { return nil }
        var next = request
        // iOS drops the authorization on every redirect, also within one server.
        let isSameServer = target.hasSameOrigin(as: task.originalRequest?.url)
        for header in ["Authorization", "Cookie"] {
            next.setValue(isSameServer ? task.originalRequest?.value(forHTTPHeaderField: header) : nil, forHTTPHeaderField: header)
        }
        return next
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
