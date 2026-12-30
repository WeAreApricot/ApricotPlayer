import Foundation

/// The network as the catalogs need it. Tests replace `fetch`.
struct BroadcastHTTP: Sendable {
    /// Loads a request whose answer may have at most the given number of bytes.
    /// The rule decides about HTTP for the address and for its redirects.
    var fetch: @Sendable (_ request: URLRequest, _ limit: Int, _ rule: TransportRule) async throws -> Data

    static let live = BroadcastHTTP { request, limit, rule in
        try await CappedLoader(limit: limit, rule: rule).load(request)
    }

    /// A request without cookies or cache. A login in the address moves to a
    /// header, so it is sent only to the server it belongs to.
    static func request(_ url: URL, headers: [String: String] = [:], timeout: Double = 25) -> URLRequest {
        var address = url
        var authorization: String?
        if var parts = URLComponents(url: url, resolvingAgainstBaseURL: true), let user = parts.user {
            authorization = "Basic " + Data("\(user):\(parts.password ?? "")".utf8).base64EncodedString()
            parts.user = nil
            parts.password = nil
            address = parts.url ?? url
        }
        var request = URLRequest(url: address, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.httpShouldHandleCookies = false
        request.setValue("ApricotPlayer/iOS", forHTTPHeaderField: "User-Agent")
        if let authorization { request.setValue(authorization, forHTTPHeaderField: "Authorization") }
        for (name, value) in headers { request.setValue(value, forHTTPHeaderField: name) }
        return request
    }

    /// `URLComponents` leaves `+` alone, which servers read as a space, so a
    /// codec such as `AAC+` or a password with a plus would arrive changed.
    static func address(_ base: URL, query: [URLQueryItem]) -> URL? {
        guard var parts = URLComponents(url: base, resolvingAgainstBaseURL: true) else { return nil }
        parts.queryItems = (parts.queryItems ?? []) + query
        parts.percentEncodedQuery = parts.percentEncodedQuery?.replacing("+", with: "%2B")
        return parts.url
    }
}
