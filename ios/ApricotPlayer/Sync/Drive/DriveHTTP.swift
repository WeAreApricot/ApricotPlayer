import Foundation

/// The network of Google Drive sync. Tests replace `send`.
struct DriveHTTP: Sendable {
    var send: @Sendable (URLRequest) async throws -> (Data, HTTPURLResponse)

    static let live: DriveHTTP = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.urlCache = nil
        configuration.httpCookieStorage = nil
        configuration.httpShouldSetCookies = false
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 180
        let session = URLSession(configuration: configuration)
        return DriveHTTP { request in
            do {
                let (data, response) = try await session.data(for: request, delegate: RedirectRefusal())
                guard let response = response as? HTTPURLResponse else { throw DriveError.offline }
                return (data, response)
            } catch let error as URLError where error.code == .cancelled {
                throw CancellationError()
            } catch is URLError {
                throw DriveError.offline
            }
        }
    }()

    static func request(_ url: URL, method: String = "GET", body: Data? = nil, type: String? = nil) -> URLRequest {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData)
        request.httpMethod = method
        request.httpBody = body
        if let type { request.setValue(type, forHTTPHeaderField: "Content-Type") }
        return request
    }

    static func form(_ values: [(String, String)]) -> Data {
        var allowed = CharacterSet.alphanumerics.intersection(.init(charactersIn: "\0"..."\u{7F}"))
        allowed.insert(charactersIn: "-._~")
        let pairs = values.map { name, value in
            "\(name)=\(value.addingPercentEncoding(withAllowedCharacters: allowed) ?? "")"
        }
        return Data(pairs.joined(separator: "&").utf8)
    }
}

/// Google's API answers directly. A redirect must not receive the token.
private final class RedirectRefusal: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest
    ) async -> URLRequest? { nil }
}
