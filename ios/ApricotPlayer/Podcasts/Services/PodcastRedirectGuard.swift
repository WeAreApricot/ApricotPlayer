import Foundation

/// Follows redirects over HTTPS and gives the login only to the server it belongs to.
final class PodcastRedirectGuard: NSObject, URLSessionTaskDelegate, Sendable {
    private let origin: URL
    private let authorization: String

    init(origin: URL, authorization: String) {
        self.origin = origin
        self.authorization = authorization
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest) async -> URLRequest? {
        guard let target = request.url, target.scheme?.lowercased() == "https" else { return nil }
        var next = request
        // iOS drops the header on every redirect, also within one server.
        next.setValue(target.hasSameOrigin(as: origin) ? authorization : nil, forHTTPHeaderField: "Authorization")
        return next
    }
}
