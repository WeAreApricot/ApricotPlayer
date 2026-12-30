import Foundation
import Testing
@testable import ApricotPlayer

struct VaultClientTests {
    let transport = VaultFakeTransport()
    let client: VaultClient

    init() {
        client = VaultClient(transport: transport)
        transport.acceptLogin()
    }

    private let audio = VaultFakeTransport.Reply(type: "audio/mpeg", name: "movie.mp3", body: Data("sound".utf8))
    private let loginRedirect = VaultFakeTransport.Reply(url: "https://direct.audiovault.net/login", body: Data(VaultSample.loginPage.utf8))

    private func download() async throws -> VaultClient.Payload {
        let payload = try await client.download(VaultSample.movie) { _, _ in }
        try? FileManager.default.removeItem(at: payload.file)
        return payload
    }

    @Test func browsesWithoutAccount() async throws {
        transport.reply("GET", "/", .init(body: Data(VaultSample.homePage.utf8)))
        #expect(try await client.recent(.movies).titles == [VaultSample.movie])
        #expect(transport.requests.count == 1)
    }

    @Test func sendsEscapedLoginForm() async throws {
        try await client.signIn(VaultSample.credentials)
        let body = try #require(transport.requests.last?.httpBody)
        #expect(String(decoding: body, as: UTF8.self)
            == "_token=t%261&email=a%2Bb%40example.com&password=p%26ss%3D1%20%C5%A1&remember=on")
    }

    @Test func reportsWrongPassword() async {
        transport.reply("POST", "/login", loginRedirect)
        await #expect(throws: VaultError.loginFailed) { try await client.signIn(VaultSample.credentials) }
    }

    @Test func requiresAccountBeforeDownload() async {
        await #expect(throws: VaultError.loginRequired) { try await download() }
        #expect(transport.requests.isEmpty)
    }

    @Test func signsInAgainOnceAfterSessionExpires() async throws {
        try await client.signIn(VaultSample.credentials)
        transport.reply("GET", "/download/101", loginRedirect, audio)
        #expect(try await download().suggestedName == "movie.mp3")
        #expect(transport.requests(to: "/download/101") == 2)
    }

    @Test func stopsWhenFreshSessionIsRefused() async throws {
        await client.use(VaultSample.credentials)
        transport.reply("GET", "/download/101", loginRedirect)
        await #expect(throws: VaultError.accessDenied) { try await download() }
        #expect(transport.requests(to: "/download/101") == 1)
    }

    @Test(arguments: [(403, VaultError.accessDenied), (404, .notFound), (429, .accessDenied), (503, .serverUnavailable)])
    func explainsStatus(_ status: Int, _ error: VaultError) async {
        await client.use(VaultSample.credentials)
        transport.reply("GET", "/download/101", .init(status: status))
        await #expect(throws: error) { try await download() }
    }

    @Test func refusesPageInsteadOfAudio() async {
        await client.use(VaultSample.credentials)
        transport.reply("GET", "/download/101", .init(body: Data("<p>Sorry</p>".utf8)))
        await #expect(throws: VaultError.notAudio) { try await download() }
    }

    @Test func hidesCredentialsFromLogs() {
        var dumped = ""
        dump(VaultSample.credentials, to: &dumped)
        let text = "\(VaultSample.credentials) \(String(reflecting: VaultSample.credentials)) \(dumped)"
        #expect(text.contains("example.com") == false)
        #expect(text.contains("p&ss") == false)
    }
}
