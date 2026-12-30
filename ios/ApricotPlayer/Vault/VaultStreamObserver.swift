import Foundation
import Synchronization

/// Turns the events of one transfer into a response and a stream of its content.
final class VaultStreamObserver: VaultRedirectPolicy, URLSessionDataDelegate, @unchecked Sendable {
    // Unchecked because NSObject subclasses cannot prove it. The mutable state is inside the mutex.
    private let content: VaultOpening.Chunks.Continuation
    private let answer = Mutex<CheckedContinuation<HTTPURLResponse, any Error>?>(nil)

    private init(_ content: VaultOpening.Chunks.Continuation) {
        self.content = content
        super.init()
    }

    /// Starts the transfer and waits for its response. The transfer ends as soon as nobody keeps the content,
    /// so nothing here may hold it.
    static func open(_ task: URLSessionDataTask) async throws -> (VaultOpening.Chunks, HTTPURLResponse) {
        let (chunks, content) = VaultOpening.Chunks.makeStream()
        content.onTermination = { _ in task.cancel() }
        let observer = VaultStreamObserver(content)
        task.delegate = observer
        return (chunks, try await observer.response(to: task))
    }

    private func response(to task: URLSessionDataTask) async throws -> HTTPURLResponse {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                answer.withLock { $0 = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    private func finish(_ result: Result<HTTPURLResponse, any Error>) {
        let continuation = answer.withLock { answer in
            defer { answer = nil }
            return answer
        }
        continuation?.resume(with: result)
    }

    func urlSession(
        _ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
        completionHandler: @escaping @Sendable (URLSession.ResponseDisposition) -> Void
    ) {
        if let response = response as? HTTPURLResponse {
            finish(.success(response))
            completionHandler(.allow)
        } else {
            finish(.failure(VaultError.invalidPage))
            completionHandler(.cancel)
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        content.yield(data)
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        finish(.failure(error ?? VaultError.invalidPage))
        content.finish(throwing: error)
    }
}
