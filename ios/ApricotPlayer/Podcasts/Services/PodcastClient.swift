import Foundation

/// Feed downloads and the public Apple Podcasts directory. No account is involved.
struct PodcastClient: PodcastService {
    private static let maximumFeedBytes = 60_000_000
    private static let maximumDirectoryBytes = 10_000_000

    private let session: URLSession
    private let memory: TransportMemory

    init(session: URLSession? = nil) {
        memory = session == nil ? .shared : TransportMemory(file: nil)
        if let session {
            self.session = session
        } else {
            let configuration = URLSessionConfiguration.ephemeral
            configuration.timeoutIntervalForRequest = 30
            configuration.timeoutIntervalForResource = 120
            configuration.httpAdditionalHeaders = ["User-Agent": "ApricotPlayer/2.0"]
            self.session = URLSession(configuration: configuration)
        }
    }

    @concurrent
    func fetchFeed(_ url: URL, etag: String?, lastModified: String?, login: PodcastLogin?) async throws -> PodcastFetchResult {
        guard PodcastURL.isRemote(url) else { throw PodcastError.invalidAddress }
        if let login {
            // A login never travels over an unprotected connection, not even as a second attempt.
            return try await fetch(Self.secureVariant(of: url) ?? url, feedURL: url, etag: etag, lastModified: lastModified,
                                   timeout: 30, login: login)
        }
        let secure = Self.secureVariant(of: url)
        if let secure, memory.connection(to: url) != .plain {
            do {
                let result = try await fetch(secure, feedURL: url, etag: etag, lastModified: lastModified, timeout: 10)
                memory.remember(.secure, for: url)
                return result
            } catch {
                try Task.checkCancellation()
                if PodcastError(error) == .offline { throw error }
            }
        }
        let result = try await fetch(url, feedURL: url, etag: etag, lastModified: lastModified, timeout: 30)
        if secure != nil { memory.remember(.plain, for: url) }
        return result
    }

    @concurrent
    func chapters(_ url: URL, duration: Double?) async throws -> [Chapter] {
        guard PodcastURL.isRemote(url) else { throw PodcastError.invalidAddress }
        let (data, response) = try await memory.secureFirst(url) {
            try await load(URLRequest(url: $0, timeoutInterval: 15), limit: PodcastChapters.maximumBytes)
        }
        guard (200..<300).contains(response.statusCode) else { throw PodcastError.http(response.statusCode) }
        return try PodcastChapters.parse(data, duration: duration)
    }

    @concurrent
    func search(_ query: String, country: String) async throws -> [DirectoryPodcast] {
        let data = try await directory("https://itunes.apple.com/search", query: [
            "media": "podcast", "entity": "podcast", "term": query, "country": country, "limit": "50",
        ])
        return try PodcastDirectoryParser.podcasts(data)
    }

    @concurrent
    func top(_ genre: PodcastGenre, country: String) async throws -> [DirectoryPodcast] {
        let address = "https://itunes.apple.com/\(country.lowercased())/rss/toppodcasts/limit=50/genre=\(genre.rawValue)/json"
        let ids = try PodcastDirectoryParser.rankedIDs(try await directory(address, query: [:]))
        guard !ids.isEmpty else { return [] }
        let data = try await directory("https://itunes.apple.com/lookup", query: ["id": ids.joined(separator: ","), "country": country])
        return try PodcastDirectoryParser.podcasts(data, rankedBy: ids)
    }

    @concurrent
    func feedURL(appleID: String) async throws -> URL {
        let data = try await directory("https://itunes.apple.com/lookup", query: ["id": appleID, "entity": "podcast"])
        guard let podcast = try PodcastDirectoryParser.podcasts(data).first else { throw PodcastError.noFeedForPodcast }
        return podcast.feedURL
    }

    /// Many older feeds publish an HTTP address although the server supports HTTPS.
    static func secureVariant(of url: URL) -> URL? {
        guard url.scheme?.lowercased() == "http", url.port == nil,
              var parts = URLComponents(url: url, resolvingAgainstBaseURL: true) else { return nil }
        parts.scheme = "https"
        return parts.url
    }

    private func fetch(_ url: URL, feedURL: URL, etag: String?, lastModified: String?, timeout: TimeInterval,
                       login: PodcastLogin? = nil) async throws -> PodcastFetchResult {
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: timeout)
        request.setValue("application/rss+xml, application/atom+xml, application/xml;q=0.9, */*;q=0.5", forHTTPHeaderField: "Accept")
        if let etag { request.setValue(etag, forHTTPHeaderField: "If-None-Match") }
        if let lastModified { request.setValue(lastModified, forHTTPHeaderField: "If-Modified-Since") }
        var guardian: PodcastRedirectGuard?
        if let login {
            guard url.scheme?.lowercased() == "https" else { throw PodcastError.insecure }
            request.httpShouldHandleCookies = false
            request.setValue(login.authorization, forHTTPHeaderField: "Authorization")
            guardian = PodcastRedirectGuard(origin: url, authorization: login.authorization)
        }
        let (data, response) = try await load(request, limit: Self.maximumFeedBytes, delegate: guardian)
        if response.statusCode == 401 { throw PodcastError.loginRequired }
        if response.statusCode == 304, etag != nil || lastModified != nil { return .notModified }
        guard (200..<300).contains(response.statusCode) else { throw PodcastError.http(response.statusCode) }
        guard let finalURL = response.url, PodcastURL.isRemote(finalURL) else { throw PodcastError.invalidAddress }
        var document = try PodcastFeedParser.parse(data, sourceURL: finalURL, feedID: PodcastURL.key(feedURL))
        document.etag = response.value(forHTTPHeaderField: "ETag")
        document.lastModified = response.value(forHTTPHeaderField: "Last-Modified")
        return .document(document)
    }

    private func directory(_ address: String, query: [String: String]) async throws -> Data {
        guard var parts = URLComponents(string: address) else { throw PodcastError.invalidAddress }
        if !query.isEmpty {
            parts.queryItems = query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
            // URLComponents leaves "+" alone, but servers read it as a space.
            parts.percentEncodedQuery = parts.percentEncodedQuery?.replacing("+", with: "%2B")
        }
        guard let url = parts.url else { throw PodcastError.invalidAddress }
        let (data, response) = try await load(URLRequest(url: url), limit: Self.maximumDirectoryBytes, rule: .fixed)
        guard response.statusCode == 200 else { throw PodcastError.http(response.statusCode) }
        guard let host = response.url?.host()?.lowercased(), response.url?.scheme == "https",
              host == "apple.com" || host.hasSuffix(".apple.com") else { throw PodcastError.invalidResponse }
        return data
    }

    /// Stops reading as soon as the response passes the limit, even without a declared length.
    private func load(_ request: URLRequest, limit: Int, rule: TransportRule = .open,
                      delegate: PodcastRedirectGuard? = nil) async throws -> (Data, HTTPURLResponse) {
        let guardian: any URLSessionTaskDelegate = delegate ?? RedirectGuard(rule: rule)
        let (bytes, response) = try await session.bytes(for: request, delegate: guardian)
        guard let response = response as? HTTPURLResponse else { throw PodcastError.network }
        guard response.expectedContentLength <= limit else { throw PodcastError.tooLarge }
        var data = Data()
        data.reserveCapacity(Int(max(response.expectedContentLength, 65_536)))
        for try await byte in bytes {
            data.append(byte)
            if data.count > limit { throw PodcastError.tooLarge }
        }
        return (data, response)
    }
}
