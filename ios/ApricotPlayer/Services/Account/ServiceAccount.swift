import Foundation

/// The sign-in to one online service. The refresh token lives in the Keychain,
/// the access token only in memory. Neither is ever logged or put into an error.
@MainActor @Observable
final class ServiceAccount {
    static let youtube = ServiceProvider.youtube.map { ServiceAccount(provider: $0) }
    static let spotify = ServiceProvider.spotify.map { ServiceAccount(provider: $0) }

    private struct Answer: Decodable {
        var accessToken: String?
        var refreshToken: String?
        var scope: String?
        var expires: Double?
        var error: String?

        enum CodingKeys: String, CodingKey {
            case accessToken = "access_token", refreshToken = "refresh_token"
            case scope, error, expires = "expires_in"
        }
    }

    let provider: ServiceProvider
    private(set) var isSignedIn: Bool

    @ObservationIgnored private let http: ServiceHTTP
    @ObservationIgnored private let secrets: any SecretStore
    @ObservationIgnored private var access: (token: String, until: Date)?
    /// Spotify replaces the refresh token with every use, so only one refresh may run at a time.
    @ObservationIgnored private var refresh: Task<String, any Error>?
    /// Changes with every sign-in and sign-out. A late answer to an earlier one is dropped.
    private(set) var generation = 0
    /// Runs when a sign-in ends, also when the service cancelled it, so nothing of it stays for the next account.
    @ObservationIgnored var ended: () -> Void = {}
    /// When the service asked for a pause, the time it ends.
    @ObservationIgnored private(set) var pausedUntil = ContinuousClock.now

    init(
        provider: ServiceProvider, http: ServiceHTTP = .live,
        secrets: any SecretStore = KeychainSecretStore(service: "ApricotPlayer.Services")
    ) {
        self.provider = provider
        self.http = http
        self.secrets = secrets
        isSignedIn = (try? secrets.read(provider.secret)) != nil
    }

    func signIn(_ authorization: ServiceAuthorization, callback: URL) async throws {
        let code = try authorization.code(from: callback)
        forget()
        let run = generation
        let answer = try await exchange([
            ("grant_type", "authorization_code"), ("redirect_uri", provider.redirect),
            ("code_verifier", authorization.verifier), ("code", code),
        ])
        // The user can leave out a permission on the service's page.
        let granted = Set((answer.scope ?? "").split(separator: " ").map(String.init))
        guard granted.isEmpty || granted.isSuperset(of: provider.scopes) else { throw ServiceError.permissions }
        guard answer.refreshToken != nil else { throw ServiceError.denied }
        _ = try keep(answer, run: run)
        isSignedIn = true
    }

    /// Forgets the sign-in on this iPhone.
    func signOut() throws {
        forget()
        do { try secrets.remove(provider.secret) } catch { throw ServiceError.keychain }
        isSignedIn = false
    }

    /// Also asks the service to cancel the permission. The sign-in stays when that fails, so it can be repeated.
    /// Returns `false` when another sign-in has replaced this one in the meantime.
    func revoke() async throws -> Bool {
        let run = generation
        if let revoke = provider.revoke, let saved = try saved() {
            let body = DriveHTTP.form([("token", saved)])
            let (_, response) = try await http.send(
                DriveHTTP.request(revoke, method: "POST", body: body, type: "application/x-www-form-urlencoded")
            )
            // 400 means the permission was already cancelled.
            guard (200..<300).contains(response.statusCode) || response.statusCode == 400 else { throw ServiceError.offline }
            // Another account can sign in while the service is answering.
            guard run == generation else { return false }
        }
        try signOut()
        return true
    }

    /// Sends the request with the sign-in and repeats it once when the service no longer accepts the token.
    /// What was asked with one sign-in never continues with another.
    func send(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let run = generation
        let token = try await token()
        var answer = try await answer(to: request, token, run: run)
        if answer.1.statusCode == 401 {
            answer = try await self.answer(to: request, try await self.token(replacing: token), run: run)
        }
        if answer.1.statusCode == 429 {
            let wait = answer.1.value(forHTTPHeaderField: "Retry-After").flatMap(Int.init) ?? 30
            pausedUntil = .now + .seconds(max(1, wait))
        }
        return answer
    }

    private func answer(to request: URLRequest, _ token: String, run: Int) async throws -> (Data, HTTPURLResponse) {
        guard run == generation else { throw ServiceError.signIn }
        let answer = try await http.send(Self.signed(request, token))
        guard run == generation else { throw ServiceError.signIn }
        return answer
    }

    private static func signed(_ request: URLRequest, _ token: String) -> URLRequest {
        var request = request
        request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        return request
    }

    private func token(replacing rejected: String? = nil) async throws -> String {
        if let access, access.token != rejected, access.until > .now { return access.token }
        if let refresh { return try await refresh.value }
        let run = generation
        // Not a part of the caller, so leaving a screen cannot lose a refresh token that was just replaced.
        let task = Task { try await renew(run: run) }
        refresh = task
        defer { if run == generation { refresh = nil } }
        return try await task.value
    }

    private func renew(run: Int) async throws -> String {
        guard let saved = try saved() else { throw ServiceError.signIn }
        do {
            return try keep(try await exchange([("grant_type", "refresh_token"), ("refresh_token", saved)]), run: run)
        } catch ServiceError.signIn where run == generation {
            // The permission was cancelled or expired.
            try? signOut()
            throw ServiceError.signIn
        }
    }

    private func forget() {
        generation += 1
        refresh = nil
        access = nil
        ended()
    }

    private func saved() throws -> String? {
        do { return try secrets.read(provider.secret).map { String(decoding: $0, as: UTF8.self) } } catch { throw ServiceError.keychain }
    }

    private func keep(_ answer: Answer, run: Int) throws -> String {
        guard run == generation, let token = answer.accessToken, !token.isEmpty else { throw ServiceError.signIn }
        if let refresh = answer.refreshToken, !refresh.isEmpty {
            do { try secrets.write(Data(refresh.utf8), for: provider.secret) } catch { throw ServiceError.keychain }
        }
        access = (token, Date.now.addingTimeInterval((answer.expires ?? 0) - 60))
        return token
    }

    private func exchange(_ values: [(String, String)]) async throws -> Answer {
        let body = DriveHTTP.form(values + [("client_id", provider.clientID)])
        let (data, response) = try await http.send(
            DriveHTTP.request(provider.token, method: "POST", body: body, type: "application/x-www-form-urlencoded")
        )
        if response.statusCode == 429 { throw ServiceError.busy }
        if response.statusCode >= 500 { throw ServiceError.offline }
        guard data.count <= 65_536, let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw ServiceError.unreadable
        }
        if answer.error == "invalid_grant" { throw ServiceError.signIn }
        guard (200..<300).contains(response.statusCode) else { throw ServiceError.denied }
        return answer
    }
}
