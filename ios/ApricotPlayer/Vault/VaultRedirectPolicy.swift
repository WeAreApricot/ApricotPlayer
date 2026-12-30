import Foundation

/// Follows encrypted redirects only. A sent login form never leaves AudioVault.
class VaultRedirectPolicy: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    // Unchecked because subclasses are allowed. This class has no state.
    static func allows(_ request: URLRequest, from original: URLRequest?) -> Bool {
        guard let url = request.url else { return false }
        if original?.httpMethod == "POST" { return VaultAddress.isTrusted(url) }
        return VaultAddress.isSecure(url)
    }

    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? {
        Self.allows(request, from: task.originalRequest) ? request : nil
    }
}
