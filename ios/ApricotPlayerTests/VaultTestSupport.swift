import Foundation
import Synchronization
@testable import ApricotPlayer

/// An invented account. Tests never use the network, the Keychain or user data.
enum VaultSample {
    static let credentials = VaultCredentials(email: "a+b@example.com", password: "p&ss=1 š")
    static let movie = VaultTitle(number: "101", name: "Friends & Co: Part 1", category: .movies)
    static let show = VaultTitle(number: "7", name: "A Show", category: .shows)
    static let loginPage = #"<form method="POST"><input type="hidden" name="_token" value="t&amp;1"><input type="password" name="password"></form>"#
    static let homePage = """
        <script>var x = "<td>no</td>";</script><h3>Welcome</h3>
        <h5> Recent Shows: </h5><table><tr><th>ID</th></tr>
        <tr><td> 7 </td><td>A Show</td><td><a href='https://direct.audiovault.net/download/7'>Download</a></td></tr></table>
        <h5> Recent Movies: </h5><table>
        <tr><td>101</td><td>  Friends
          &amp; Co: Part&#32;1 </td><td><a href="/movies/101">Info</a><A HREF="/download/101">Download</A></td></tr>
        <tr><td>102</td><td>No link</td></tr>
        <tr><td>103</td><td>Elsewhere</td><td><a href="https://example.com/download/103">Download</a></td></tr></table>
        <!-- <tr><td>9</td><td>Hidden</td><td><a href="/download/9">x</a></td></tr> -->
        """
}

final class VaultFakeTransport: VaultTransport {
    struct Reply {
        var status = 200
        var url: String?
        var type = "text/html"
        var name: String?
        var body = Data()
        /// Bytes after which the connection breaks.
        var breaksAfter: Int?
        var ignoresRange = false
        /// The pause after each piece of a stream.
        var pause = Duration.zero
        var version: String?
    }

    private struct State {
        var replies: [String: [Reply]] = [:]
        var requests: [URLRequest] = []
        var pauseLogin = Duration.zero
    }

    private let state = Mutex(State())
    /// How long the login form takes.
    var pauseLogin: Duration {
        get { state.withLock { $0.pauseLogin } }
        set { state.withLock { $0.pauseLogin = newValue } }
    }
    var requests: [URLRequest] { state.withLock { $0.requests } }

    func requests(to path: String) -> Int {
        requests.count { $0.url?.path() == path }
    }

    /// Replies are used in order. The last one repeats.
    func reply(_ method: String = "GET", _ path: String, _ replies: Reply...) {
        state.withLock { $0.replies["\(method) \(path)"] = replies }
    }

    func acceptLogin() {
        reply("GET", "/login", Reply(body: Data(VaultSample.loginPage.utf8)))
        reply("POST", "/login", Reply(url: "https://direct.audiovault.net/", body: Data("<p>Welcome</p>".utf8)))
    }

    func data(for request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        let (reply, response) = try answer(request)
        if pauseLogin > .zero { try await Task.sleep(for: pauseLogin) }
        return (reply.body, response)
    }

    func stream(for request: URLRequest, isShort: Bool) async throws -> (VaultOpening.Chunks, HTTPURLResponse) {
        let (reply, whole) = try answer(request)
        var body = reply.body
        var response = whole
        var headers = ["Content-Type": reply.type, "Content-Length": String(body.count)]
        if let name = reply.name { headers["Content-Disposition"] = "attachment; filename=\"\(name)\"" }
        var status = reply.status
        if status == 200, reply.ignoresRange == false, let range = request.value(forHTTPHeaderField: "Range")?.dropFirst(6) {
            let ends = range.split(separator: "-", omittingEmptySubsequences: false).map { Int($0) }
            let start = ends[0] ?? max(body.count - (ends[1] ?? 0), 0)
            let end = ends[0] == nil ? body.count - 1 : min(ends[1] ?? .max, body.count - 1)
            headers["Content-Range"] = "bytes \(start)-\(end)/\(body.count)"
            body = body.subdata(in: start..<(end + 1))
            headers["Content-Length"] = String(body.count)
            // AudioVault does the same: the whole file is no part.
            status = start == 0 && end == reply.body.count - 1 ? 200 : 206
            if status == 200 { headers["Content-Range"] = nil }
            headers["Accept-Ranges"] = "bytes"
            headers["Last-Modified"] = reply.version
        }
        if let url = whole.url, let part = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: headers) { response = part }
        let sent = reply.breaksAfter.map { body.prefix($0) } ?? body
        return (VaultOpening.Chunks { continuation in
            let task = Task {
                var offset = 0
                while offset < sent.count, Task.isCancelled == false {
                    let end = min(offset + 16 * 1024, sent.count)
                    continuation.yield(sent.subdata(in: (sent.startIndex + offset)..<(sent.startIndex + end)))
                    offset = end
                    if reply.pause > .zero { try? await Task.sleep(for: reply.pause) }
                }
                continuation.finish(throwing: reply.breaksAfter == nil ? nil : URLError(.networkConnectionLost))
            }
            continuation.onTermination = { _ in task.cancel() }
        }, response)
    }

    private func answer(_ request: URLRequest) throws -> (Reply, HTTPURLResponse) {
        guard let url = request.url else { throw URLError(.badURL) }
        let key = "\(request.httpMethod ?? "GET") \(url.path())"
        let reply = state.withLock { state -> Reply? in
            state.requests.append(request)
            guard var replies = state.replies[key], let first = replies.first else { return nil }
            if replies.count > 1 {
                replies.removeFirst()
                state.replies[key] = replies
            }
            return first
        }
        guard let reply else { throw URLError(.notConnectedToInternet) }
        var headers = ["Content-Type": reply.type]
        if let name = reply.name { headers["Content-Disposition"] = "attachment; filename=\"\(name)\"" }
        let final = reply.url.flatMap { URL(string: $0) } ?? url
        guard let response = HTTPURLResponse(url: final, statusCode: reply.status, httpVersion: nil, headerFields: headers) else {
            throw URLError(.badServerResponse)
        }
        return (reply, response)
    }

    func download(
        for request: URLRequest,
        resuming: Data?,
        progress: @escaping @Sendable (Int64, Int64) -> Void
    ) async throws -> (URL, HTTPURLResponse) {
        let (data, response) = try await data(for: request)
        let file = URL.temporaryDirectory.appending(path: "vault-test-\(UUID().uuidString)")
        try data.write(to: file)
        progress(Int64(data.count), Int64(data.count))
        return (file, response)
    }

    func reset() async {}
}

final class VaultFakeStore: VaultCredentialStoring {
    private let value: Mutex<VaultCredentials?>

    init(_ credentials: VaultCredentials? = nil) { value = Mutex(credentials) }

    func load() -> VaultCredentials? { value.withLock { $0 } }
    func save(_ credentials: VaultCredentials) { value.withLock { $0 = credentials } }
    func delete() { value.withLock { $0 = nil } }
}

/// A folder that disappears together with the test.
final class VaultTestFolder: Sendable {
    let url = URL.temporaryDirectory.appending(path: "vault-test-\(UUID().uuidString)", directoryHint: .isDirectory)
    var files: VaultFiles { VaultFiles(root: url.appending(path: VaultFiles.folderName, directoryHint: .isDirectory)) }

    init() throws { try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: url) }

    func write(_ data: Data) throws -> URL {
        let file = url.appending(path: UUID().uuidString)
        try data.write(to: file)
        return file
    }
}
