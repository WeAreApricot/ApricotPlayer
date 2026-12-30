import Foundation
import Testing
@testable import ApricotPlayer

struct GoogleDriveTests {
    private let server = FakeDrive()

    private func client(token: @escaping @Sendable (String?) async throws -> String = { _ in "access" }) -> GoogleDrive {
        GoogleDrive(http: server.http, token: token, sleep: { _ in })
    }

    @Test func createsReadsAndReplacesOnlyTheVersionItRead() async throws {
        let drive = client()
        #expect(try await drive.stamp() == nil)
        let first = try await drive.publish(Data("one".utf8), replacing: nil)
        #expect(try await drive.download(first) == Data("one".utf8))
        let second = try await drive.publish(Data("two".utf8), replacing: first)
        #expect(try await drive.stamp() == second)
        await #expect(throws: DriveError.concurrent) { try await drive.publish(Data("old".utf8), replacing: first) }
        await #expect(throws: DriveError.concurrent) { try await drive.publish(Data("new".utf8), replacing: nil) }
        #expect(server.stateFile?.data == Data("two".utf8))
    }

    @Test func readsEveryPageAndKeepsTheOldestDuplicate() async throws {
        let drive = client()
        let first = try await drive.publish(Data("one".utf8), replacing: nil)
        server.state.withLock { state in
            for number in 0..<4 {
                var copy = state.files[0]
                copy.id = "later-\(number)"
                copy.created.addTimeInterval(Double(number + 1))
                state.files.insert(copy, at: 0)
            }
            state.pageSize = 2
        }
        let stamp = try #require(try await drive.stamp())
        #expect(stamp.id == first.id)
        #expect(stamp.superseded.count == 4)
    }

    @Test func backupsUseTheMarkedFolderAndOnlyAutomaticOnesAreRemoved() async throws {
        let drive = client()
        for name in ["automatic-1.apricot", "manual-1.apricot"] { try await drive.saveCopy(name, Data("x".utf8)) }
        let backups = try await drive.backups()
        #expect(Set(backups.map(\.name)) == ["automatic-1.apricot", "manual-1.apricot"])
        for backup in backups { try await drive.trashCopy(backup) }
        #expect(try await drive.backups().map(\.name) == ["manual-1.apricot"])
        // One folder for both.
        #expect(server.state.withLock { $0.files.count { $0.type.hasSuffix("folder") } } == 1)
    }

    @Test func temporaryErrorsAreRepeatedAndOthersAreNot() async throws {
        let drive = client()
        server.fail("GET", status: 503, times: 3)
        #expect(try await drive.stamp() == nil)
        server.fail("GET", status: 403, body: #"{"error":{"errors":[{"reason":"userRateLimitExceeded"}]}}"#)
        #expect(try await drive.stamp() == nil)
        server.fail("GET", status: 500, times: 4)
        await #expect(throws: DriveError.offline) { try await drive.stamp() }
        server.fail("GET", status: 403, body: #"{"error":{"errors":[{"reason":"insufficientPermissions"}]}}"#)
        await #expect(throws: DriveError.forbidden) { try await drive.stamp() }
        server.fail("POST", status: 403, body: #"{"error":{"errors":[{"reason":"storageQuotaExceeded"}]}}"#)
        await #expect(throws: DriveError.quota) { try await drive.publish(Data(), replacing: nil) }
        // A creation that may have succeeded is not sent twice.
        server.fail("POST", status: 503, runs: true)
        await #expect(throws: DriveError.offline) { try await drive.publish(Data(), replacing: nil) }
        #expect(server.state.withLock { $0.files.count } == 1)
    }

    @Test func expiredTokenIsRenewedOnceAndRevokedAccessAsksForSignIn() async throws {
        let configuration = try #require(DriveConfiguration(clientID: "test.apps.googleusercontent.com"))
        let secrets = MemorySecretStore()
        try secrets.write(Data("refresh".utf8), for: "drive.refresh")
        let account = GoogleAccount(configuration: configuration, http: server.http, secrets: secrets)
        let drive = client { try await account.token(replacing: $0) }
        server.fail("GET", status: 401)
        #expect(try await drive.stamp() == nil)
        server.fail("GET", status: 401, times: 2)
        await #expect(throws: DriveError.signIn) { try await drive.stamp() }
        server.state.withLock {
            $0.isRevoked = true
            $0.faults = [("GET", 401, "{}", false)]
        }
        await #expect(throws: DriveError.signIn) { try await drive.stamp() }
    }
}

struct GoogleSignInTests {
    @Test("Only a real iOS client ID turns sign-in on", arguments: [nil, "", " ", "abc", ".apps.googleusercontent.com"])
    func missingClient(id: String?) {
        #expect(DriveConfiguration(clientID: id) == nil)
    }

    @Test func requestAsksForTheDesktopsAccessAndHidesTheVerifier() throws {
        let configuration = try #require(DriveConfiguration(clientID: "123-abc.apps.googleusercontent.com"))
        let authorization = GoogleAuthorization(configuration: configuration)
        let url = try #require(authorization.url)
        let items = try #require(URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems)
        let query = Dictionary(uniqueKeysWithValues: items.map { ($0.name, $0.value) })
        #expect(query["scope"] == "https://www.googleapis.com/auth/drive.appdata https://www.googleapis.com/auth/drive.file")
        #expect(query["redirect_uri"] == "com.googleusercontent.apps.123-abc:/oauth2redirect")
        #expect(query["code_challenge_method"] == "S256")
        #expect(!url.absoluteString.contains(authorization.verifier))
        #expect((43...128).contains(authorization.verifier.count))
    }

    @Test func callbackNeedsThisRequestsState() throws {
        let configuration = try #require(DriveConfiguration(clientID: "1.apps.googleusercontent.com"))
        let authorization = GoogleAuthorization(configuration: configuration)
        func code(_ query: String) throws -> String {
            try authorization.code(from: try #require(URL(string: "\(configuration.redirect)?\(query)")))
        }
        #expect(try code("state=\(authorization.state)&code=a%2Bb") == "a+b")
        for query in ["code=a", "state=other&code=a", "state=\(authorization.state)&error=access_denied",
                      "state=\(authorization.state)&code=a&code=b", "state=\(authorization.state)&state=x&code=a"] {
            #expect(throws: DriveError.denied) { try code(query) }
        }
    }
}
