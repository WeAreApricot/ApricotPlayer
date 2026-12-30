import Foundation

/// Talks to AudioVault. The catalog is public, downloads need the user's own account.
actor VaultClient {
    struct Catalog: Equatable, Sendable {
        var titles: [VaultTitle]
        var nextPage: URL?
    }

    struct Payload: Sendable {
        var file: URL
        var suggestedName: String?
        var contentType: String?
    }

    private let transport: any VaultTransport
    private var credentials: VaultCredentials?
    private var isSignedIn = false

    init(transport: any VaultTransport = VaultURLSessionTransport()) {
        self.transport = transport
    }

    // MARK: Catalog

    func recent(_ category: VaultCategory) async throws -> Catalog {
        let page = try await page(VaultAddress.home)
        return Catalog(titles: page.titles(in: category, section: category.recentSection))
    }

    func search(_ query: String, in category: VaultCategory) async throws -> Catalog {
        try await catalog(at: VaultAddress.catalog(category, query: query), category: category)
    }

    func catalog(at url: URL, category: VaultCategory) async throws -> Catalog {
        let page = try await page(url)
        return Catalog(titles: page.titles(in: category), nextPage: page.nextPage)
    }

    // MARK: Account

    /// Keeps a remembered account for the first download without contacting AudioVault.
    func use(_ credentials: VaultCredentials?) {
        self.credentials = credentials
        isSignedIn = false
    }

    func signIn(_ credentials: VaultCredentials) async throws {
        isSignedIn = false
        await transport.reset()
        let form = try await page(VaultAddress.login)
        guard form.token.isEmpty == false, form.hasPasswordField else { throw VaultError.loginPage }

        var request = URLRequest(url: VaultAddress.login)
        request.httpMethod = "POST"
        request.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        request.httpBody = Data(VaultAddress.form([
            ("_token", form.token),
            ("email", credentials.email),
            ("password", credentials.password),
            ("remember", "on")
        ]).utf8)
        let (data, response) = try await transport.data(for: request)
        try Self.check(response)
        guard let url = response.url, VaultAddress.isTrusted(url) else { throw VaultError.untrustedAddress }
        if VaultAddress.isLogin(url) || Self.parse(data).hasPasswordField { throw VaultError.loginFailed }
        self.credentials = credentials
        isSignedIn = true
    }

    func signOut() async {
        credentials = nil
        isSignedIn = false
        await transport.reset()
    }

    // MARK: Download

    /// Fetches the whole title in one request, because AudioVault limits the number of downloads per day.
    /// `willRequest` runs before each request that may count toward that limit.
    func download(
        _ title: VaultTitle,
        resuming: Data? = nil,
        willRequest: @Sendable () async throws -> Void = {},
        progress: @escaping @Sendable (_ received: Int64, _ expected: Int64) -> Void
    ) async throws -> Payload {
        if isSignedIn {
            do {
                return try await requestDownload(title, resuming: resuming, willRequest: willRequest, progress: progress)
            } catch VaultError.loginRequired {
                // The session expired since the last sign-in. One new attempt is enough.
            }
        }
        guard let credentials else { throw VaultError.loginRequired }
        try await signIn(credentials)
        do {
            return try await requestDownload(title, resuming: resuming, willRequest: willRequest, progress: progress)
        } catch VaultError.loginRequired {
            // The account is right, but AudioVault still refuses the download.
            throw VaultError.accessDenied
        }
    }

    private func requestDownload(
        _ title: VaultTitle,
        resuming: Data?,
        willRequest: @Sendable () async throws -> Void,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> Payload {
        try await willRequest()
        let file: URL
        let response: HTTPURLResponse
        do {
            (file, response) = try await transport.download(for: URLRequest(url: title.downloadURL), resuming: resuming, progress: progress)
        } catch let error as URLError where resuming != nil && VaultError.isCancellation(error) == false {
            // Without a connection the earlier part is still good. Any other error means that it is gone.
            guard VaultError.from(error) == .offline, let resuming else { throw VaultError.cannotResume }
            throw VaultInterruption(resumeData: resuming, reason: error)
        }
        do {
            try Self.check(response)
            guard let url = response.url, VaultAddress.isSecure(url) else { throw VaultError.untrustedAddress }
            if VaultAddress.isLogin(url) {
                isSignedIn = false
                throw VaultError.loginRequired
            }
            guard response.mimeType?.lowercased() != "text/html" else { throw VaultError.notAudio }
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        return Payload(file: file, suggestedName: response.suggestedFilename, contentType: response.mimeType)
    }

    // MARK: Pages

    private func page(_ url: URL) async throws -> VaultPage {
        guard VaultAddress.isTrusted(url) else { throw VaultError.untrustedAddress }
        let (data, response) = try await transport.data(for: URLRequest(url: url))
        try Self.check(response)
        guard let final = response.url, VaultAddress.isTrusted(final) else { throw VaultError.untrustedAddress }
        guard data.count <= VaultLimits.page else { throw VaultError.invalidPage }
        let page = Self.parse(data)
        if VaultAddress.isLogin(final), VaultAddress.isLogin(url) == false { throw VaultError.loginRequired }
        return page
    }

    private static func parse(_ data: Data) -> VaultPage {
        VaultPageParser.parse(String(decoding: data, as: UTF8.self))
    }

    private static func check(_ response: HTTPURLResponse) throws {
        switch response.statusCode {
        case 200..<300: return
        case 300..<400: throw VaultError.untrustedAddress
        case 401, 403, 429: throw VaultError.accessDenied
        case 404, 410: throw VaultError.notFound
        case 419: throw VaultError.loginPage
        case 500...: throw VaultError.serverUnavailable
        default: throw VaultError.unexpectedStatus(response.statusCode)
        }
    }
}
