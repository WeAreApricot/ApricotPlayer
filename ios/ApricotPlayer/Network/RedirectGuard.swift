import Foundation
import Synchronization

/// Follows redirects by the rule of the source. A login goes only to the
/// server it belongs to.
final class RedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    private let rule: TransportRule
    private let refused = Mutex(false)

    init(rule: TransportRule) {
        self.rule = rule
    }

    /// Whether the server wanted to continue where the rule does not allow.
    var hasRefused: Bool { refused.withLock { $0 } }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        guard let target = request.url, let hop = response.url ?? task.currentRequest?.url else { return nil }
        guard rule.permitsRedirect(from: hop, to: target) else {
            refused.withLock { $0 = true }
            return nil
        }
        return Self.next(request, after: task.originalRequest)
    }

    /// iOS drops the authorization on every redirect, also within one server.
    static func next(_ request: URLRequest, after original: URLRequest?) -> URLRequest {
        var next = request
        let isSameServer = request.url?.hasSameOrigin(as: original?.url) == true
        for header in ["Authorization", "Cookie"] {
            next.setValue(isSameServer ? original?.value(forHTTPHeaderField: header) : nil, forHTTPHeaderField: header)
        }
        return next
    }
}
