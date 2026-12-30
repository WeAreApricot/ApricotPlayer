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
    /// A sign-in in progress, shared by everybody who needs it.
    private var login: Task<Void, any Error>?
    /// Addresses at the storage server where AudioVault sent earlier requests. They hold a signature and stay in memory.
    private var storage: [VaultTitle.ID: URL] = [:]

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
        storage = [:]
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
        try await signedIn {
            try await requestDownload(title, resuming: resuming, willRequest: willRequest, progress: progress)
        }
    }

    private func signedIn<T: Sendable>(_ work: () async throws -> T) async throws -> T {
        if isSignedIn {
            do {
                return try await work()
            } catch VaultError.loginRequired {
                // The session expired since the last sign-in. One new attempt is enough.
            }
        }
        try await signInAgain()
        do {
            return try await work()
        } catch VaultError.loginRequired {
            // The account is right, but AudioVault still refuses the title.
            throw VaultError.accessDenied
        }
    }

    /// A second sign-in at the same time would throw away the cookies of the first one.
    private func signInAgain() async throws {
        if let login { return try await login.value }
        guard let credentials else { throw VaultError.loginRequired }
        let task = Task { try await signIn(credentials) }
        login = task
        defer { login = nil }
        try await task.value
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
            _ = try checkMedia(response)
        } catch {
            try? FileManager.default.removeItem(at: file)
            throw error
        }
        return Payload(file: file, suggestedName: response.suggestedFilename, contentType: response.mimeType)
    }

    /// The final address of an answer with media.
    private func checkMedia(_ response: HTTPURLResponse) throws -> URL {
        try Self.check(response)
        guard let url = response.url, VaultAddress.isSecure(url) else { throw VaultError.untrustedAddress }
        if VaultAddress.isLogin(url) {
            isSignedIn = false
            throw VaultError.loginRequired
        }
        guard response.mimeType?.lowercased() != "text/html" else { throw VaultError.notAudio }
        return url
    }

    // MARK: Listening

    /// Opens a part of a title. `willRequest` runs before each request to AudioVault, but not before one that goes
    /// straight to its storage server.
    func open(
        _ number: VaultTitle.ID,
        _ range: VaultByteRange,
        willRequest: @Sendable () async throws -> Void = {}
    ) async throws -> VaultOpening {
        if let address = storage[number] {
            do {
                return try await requestPart(of: address, range).opening
            } catch let error as VaultError {
                // The signature has expired. AudioVault gives a new one.
                guard error != .tooLarge else { throw error }
                storage[number] = nil
            }
        }
        return try await signedIn {
            try await willRequest()
            let (opening, address) = try await requestPart(of: VaultAddress.download(number), range)
            if VaultAddress.isTrusted(address) == false { storage[number] = address }
            return opening
        }
    }

    private func requestPart(of url: URL, _ range: VaultByteRange) async throws -> (opening: VaultOpening, address: URL) {
        var request = URLRequest(url: url)
        request.setValue(range.header, forHTTPHeaderField: "Range")
        // Positions in a compressed answer would mean something else.
        request.setValue("identity", forHTTPHeaderField: "Accept-Encoding")
        let (chunks, response) = try await transport.stream(for: request)
        let address = try checkMedia(response)
        var opening = VaultOpening(suggestedName: response.suggestedFilename, contentType: response.mimeType, chunks: chunks)
        if response.statusCode == 206 {
            guard let part = VaultByteRange.parse(response.value(forHTTPHeaderField: "Content-Range")) else {
                throw VaultError.invalidPage
            }
            opening.isPartial = true
            opening.acceptsRanges = true
            opening.start = part.range.lowerBound
            opening.total = part.total
        } else {
            if response.expectedContentLength > 0 { opening.total = response.expectedContentLength }
            opening.acceptsRanges = response.value(forHTTPHeaderField: "Accept-Ranges")?.lowercased() == "bytes"
        }
        guard opening.total ?? 0 <= VaultLimits.download else { throw VaultError.tooLarge }
        return (opening, address)
    }

    /// Reads only the list of files at the end of a season package.
    func package(_ number: VaultTitle.ID, willRequest: @Sendable () async throws -> Void = {}) async throws -> VaultPackage {
        let tail = try await part(number, .last(VaultLimits.packageTail), willRequest: willRequest)
        let length = tail.total
        var window = tail
        // The list of a very large package can begin before the first piece.
        for _ in 0..<3 {
            do {
                let entries = try VaultArchive.readEntries(length: UInt64(length)) { offset, count in
                    let start = Int64(offset) - window.start
                    guard start >= 0 else { throw VaultArchive.Missing(start: Int64(offset)) }
                    guard start + Int64(count) <= Int64(window.data.count) else { throw VaultError.damagedPackage }
                    return window.data.subdata(in: Int(start)..<(Int(start) + count))
                }
                return try VaultPackage(number: number, length: length, entries: entries)
            } catch let missing as VaultArchive.Missing {
                guard length - missing.start <= VaultLimits.packageList else { throw VaultError.damagedPackage }
                let before = try await part(number, .from(missing.start, through: window.start - 1), willRequest: willRequest)
                guard before.start == missing.start, before.total == length,
                      Int64(before.data.count) == window.start - missing.start else { throw VaultError.invalidPage }
                window = (before.start, length, before.data + window.data)
            }
        }
        throw VaultError.damagedPackage
    }

    private func part(
        _ number: VaultTitle.ID, _ range: VaultByteRange, willRequest: @Sendable () async throws -> Void
    ) async throws -> (start: Int64, total: Int64, data: Data) {
        let opening = try await open(number, range, willRequest: willRequest)
        // Without support for ranges the whole package would arrive.
        guard opening.acceptsRanges, let total = opening.total else { throw VaultError.cannotStream }
        var data = Data()
        for try await chunk in opening.chunks {
            data += chunk
            guard data.count <= VaultLimits.packageList else { throw VaultError.invalidPage }
        }
        try Task.checkCancellation()
        return (opening.start, total, data)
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
