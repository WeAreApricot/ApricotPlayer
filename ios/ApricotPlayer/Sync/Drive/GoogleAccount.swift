import Foundation

/// The sign-in. The refresh token lives in the Keychain, the access token only
/// in memory. Neither is ever logged or put into an error.
actor GoogleAccount {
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

    private static let key = "drive.refresh"
    private let configuration: DriveConfiguration
    private let http: DriveHTTP
    private let secrets: any SecretStore
    private var access: (token: String, until: Date)?

    init(configuration: DriveConfiguration, http: DriveHTTP, secrets: any SecretStore) {
        self.configuration = configuration
        self.http = http
        self.secrets = secrets
    }

    func isSignedIn() throws -> Bool {
        do { return try secrets.read(Self.key) != nil } catch { throw DriveError.local }
    }

    func finish(_ authorization: GoogleAuthorization, callback: URL) async throws {
        let answer = try await exchange([
            ("grant_type", "authorization_code"), ("redirect_uri", configuration.redirect),
            ("code_verifier", authorization.verifier), ("code", try authorization.code(from: callback)),
        ])
        // The user can leave out a permission on Google's page.
        let granted = Set((answer.scope ?? "").split(separator: " ").map(String.init))
        guard granted.isEmpty || granted.isSuperset(of: GoogleAuthorization.scopes) else { throw DriveError.forbidden }
        guard answer.refreshToken != nil else { throw DriveError.signIn }
        _ = try keep(answer)
    }

    /// - Parameter rejected: a token Google no longer accepts.
    func token(replacing rejected: String? = nil) async throws -> String {
        if let access, access.token != rejected, access.until > .now { return access.token }
        access = nil
        let saved: Data?
        do { saved = try secrets.read(Self.key) } catch { throw DriveError.local }
        guard let saved else { throw DriveError.signIn }
        return try keep(try await exchange([
            ("grant_type", "refresh_token"), ("refresh_token", String(decoding: saved, as: UTF8.self)),
        ]))
    }

    /// Only forgets the sign-in here. Revoking it could also sign out the computers.
    func signOut() throws {
        access = nil
        do { try secrets.remove(Self.key) } catch { throw DriveError.local }
    }

    private func keep(_ answer: Answer) throws -> String {
        guard let token = answer.accessToken, !token.isEmpty else { throw DriveError.signIn }
        if let refresh = answer.refreshToken, !refresh.isEmpty {
            do { try secrets.write(Data(refresh.utf8), for: Self.key) } catch { throw DriveError.local }
        }
        access = (token, Date.now.addingTimeInterval((answer.expires ?? 0) - 60))
        return token
    }

    private func exchange(_ values: [(String, String)]) async throws -> Answer {
        guard let url = URL(string: "https://oauth2.googleapis.com/token") else { throw DriveError.local }
        let body = DriveHTTP.form(values + [("client_id", configuration.clientID)])
        let (data, response) = try await http.send(
            DriveHTTP.request(url, method: "POST", body: body, type: "application/x-www-form-urlencoded")
        )
        if response.statusCode == 429 || response.statusCode >= 500 { throw DriveError.offline }
        guard data.count <= 65_536, let answer = try? JSONDecoder().decode(Answer.self, from: data) else {
            throw DriveError.offline
        }
        // The user removed the access or it expired.
        if answer.error == "invalid_grant" { throw DriveError.signIn }
        guard (200..<300).contains(response.statusCode) else { throw DriveError.denied }
        return answer
    }
}
