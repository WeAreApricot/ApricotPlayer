import Foundation
import Testing
@testable import ApricotPlayer

@MainActor struct ServiceAccountTests {
    private let service = FakeService()
    private let secrets = MemorySecretStore()
    private let request = URLRequest(url: URL(string: "https://api.spotify.com/v1/me")!)

    private var saved: String? {
        (try? secrets.read(FakeService.provider.secret)).map { String(decoding: $0, as: UTF8.self) }
    }

    @Test func signInUsesOnlyItsOwnAnswer() async throws {
        let account = ServiceAccount(provider: FakeService.provider, http: service.http, secrets: secrets)
        let authorization = ServiceAuthorization(provider: FakeService.provider)
        let items = try #require(URLComponents(url: authorization.url, resolvingAgainstBaseURL: false)?.queryItems)
        #expect(items.contains { $0.name == "code_challenge" && $0.value == PKCE.challenge(of: authorization.verifier) })
        #expect(!authorization.url.absoluteString.contains(authorization.verifier))

        let foreign = try #require(URL(string: "apricotplayer-spotify://callback?code=x&state=other"))
        await #expect(throws: ServiceError.denied) { try await account.signIn(authorization, callback: foreign) }
        #expect(service.requests.isEmpty)
        #expect(!account.isSignedIn)

        service.answer("api/token", #"{"access_token":"a1","refresh_token":"r1","expires_in":3600}"#)
        let own = try #require(URL(string: "apricotplayer-spotify://callback?code=x&state=\(authorization.state)"))
        try await account.signIn(authorization, callback: own)
        #expect(account.isSignedIn)
        #expect(saved == "r1")
    }

    @Test func missingPermissionDoesNotSignIn() async throws {
        let account = ServiceAccount(provider: FakeService.provider, http: service.http, secrets: secrets)
        let authorization = ServiceAuthorization(provider: FakeService.provider)
        service.answer("api/token", #"{"access_token":"a1","refresh_token":"r1","expires_in":3600,"scope":"user-library-read"}"#)
        let callback = try #require(URL(string: "apricotplayer-spotify://callback?code=x&state=\(authorization.state)"))
        await #expect(throws: ServiceError.permissions) { try await account.signIn(authorization, callback: callback) }
        #expect(!account.isSignedIn)
        #expect(saved == nil)
    }

    @Test func refreshRunsOnceAndKeepsTheNewToken() async throws {
        let account = service.account(secrets: secrets)
        service.answer("api/token", #"{"access_token":"a1","refresh_token":"refresh2","expires_in":3600}"#)
        for _ in 0..<3 { service.answer("v1/me", "{}") }
        async let first = account.send(request)
        async let second = account.send(request)
        async let third = account.send(request)
        _ = try await (first, second, third)
        #expect(service.requests.filter { $0.url?.path() == "/api/token" }.count == 1)
        #expect(saved == "refresh2")
        #expect(service.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer a1")
    }

    @Test func rejectedTokenIsReplacedOnce() async throws {
        let account = service.account(secrets: secrets)
        service.answer("api/token", #"{"access_token":"a1","expires_in":3600}"#)
        service.answer("v1/me", status: 401)
        service.answer("api/token", #"{"access_token":"a2","expires_in":3600}"#)
        service.answer("v1/me", "{}")
        let (_, response) = try await account.send(request)
        #expect(response.statusCode == 200)
        #expect(service.requests.last?.value(forHTTPHeaderField: "Authorization") == "Bearer a2")
        #expect(saved == "refresh1")
    }

    /// The request of one account must not be repeated with the sign-in of the next one.
    @Test func aRequestEndsWithItsSignIn() async throws {
        let account = service.account(secrets: secrets)
        service.answer("api/token", #"{"access_token":"a1","expires_in":3600}"#)
        service.answer("v1/me", status: 401)
        service.answer("api/token", #"{"access_token":"b1","refresh_token":"other","expires_in":3600}"#)
        let authorization = ServiceAuthorization(provider: FakeService.provider)
        let callback = try #require(URL(string: "apricotplayer-spotify://callback?code=x&state=\(authorization.state)"))
        service.before.withLock {
            $0 = ("v1/me", {
                try? account.signOut()
                try? await account.signIn(authorization, callback: callback)
            })
        }
        await #expect(throws: ServiceError.signIn) { try await account.send(request) }
        #expect(account.isSignedIn)
        #expect(saved == "other")
        #expect(!service.requests.contains { $0.value(forHTTPHeaderField: "Authorization") == "Bearer b1" })
    }

    @Test func cancelledPermissionSignsOut() async {
        let account = service.account(secrets: secrets)
        service.answer("api/token", #"{"error":"invalid_grant"}"#, status: 400)
        await #expect(throws: ServiceError.signIn) { try await account.send(request) }
        #expect(!account.isSignedIn)
        #expect(saved == nil)
    }

    @Test func offlineKeepsTheSignIn() async {
        let account = service.account(secrets: secrets)
        await #expect(throws: ServiceError.offline) { try await account.send(request) }
        #expect(account.isSignedIn)
        #expect(saved == "refresh1")
    }

    @Test func aFailedCancellationKeepsTheSignIn() async throws {
        let youtube = ServiceProvider(
            service: .youtube, clientID: "c", scheme: "s", redirect: "s:/r", authorize: URL(string: "https://a.example")!,
            token: URL(string: "https://t.example")!, revoke: URL(string: "https://r.example/revoke")!, scopes: []
        )
        try secrets.write(Data("r+1".utf8), for: youtube.secret)
        let account = ServiceAccount(provider: youtube, http: service.http, secrets: secrets)
        service.answer("revoke", status: 503)
        await #expect(throws: ServiceError.offline) { try await account.revoke() }
        #expect(account.isSignedIn)
        // Another sign-in during the answer stays.
        service.answer("revoke")
        service.before.withLock { [secrets] in
            $0 = ("revoke", {
                try? account.signOut()
                try? secrets.write(Data("r+1".utf8), for: youtube.secret)
            })
        }
        #expect(try await !account.revoke())
        #expect(try secrets.read(youtube.secret) != nil)
        service.answer("revoke")
        #expect(try await account.revoke())
        #expect(!account.isSignedIn)
        #expect(service.text(of: service.requests.last) == "token=r%2B1")
        #expect(try secrets.read(youtube.secret) == nil)
    }
}
