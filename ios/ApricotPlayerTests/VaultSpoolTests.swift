import Foundation
import Synchronization
import Testing
@testable import ApricotPlayer

struct VaultSpoolTests {
    let transport = VaultFakeTransport()
    let client: VaultClient
    let folder: VaultTestFolder
    /// Never repeats, so a piece from the wrong place is noticed. The start makes it an MP3 file.
    let sound = Data("ID3".utf8) + Data((0..<1_500_000).flatMap { value in withUnsafeBytes(of: UInt32(value).littleEndian) { Array($0) } })

    init() async throws {
        folder = try VaultTestFolder()
        client = VaultClient(transport: transport)
        transport.acceptLogin()
        await client.use(VaultSample.credentials)
    }

    private var ranges: [String] {
        transport.requests.compactMap { $0.value(forHTTPHeaderField: "Range") }
    }

    private func spool(
        _ entry: VaultArchiveEntry? = nil, of package: VaultPackage? = nil,
        completed: @escaping @Sendable (URL, VaultSpool.Info) -> Void = { _, _ in }
    ) -> VaultSpool {
        VaultSpool(file: folder.url.appending(path: "spool"), entry: entry, packageLength: package?.length, open: { [client] range in
            try await client.open("101", range)
        }, completed: completed)
    }

    private func content(of spool: VaultSpool, from start: Int64 = 0, count: Int = .max) async throws -> Data {
        var data = Data()
        let end = min(try await spool.prepare().length, count == .max ? .max : start + Int64(count))
        while start + Int64(data.count) < end {
            data += try await spool.read(at: start + Int64(data.count), upTo: Int(min(300_000, end - start - Int64(data.count))), order: 1)
        }
        return data
    }

    @Test(.timeLimit(.minutes(1)))
    func bringsWholeRecordingWithOneRequest() async throws {
        transport.reply("GET", "/download/101", .init(type: "application/octet-stream", body: sound))
        let kept = Mutex(Data())
        let spool = spool { file, _ in kept.withLock { $0 = (try? Data(contentsOf: file)) ?? Data() } }
        #expect(try await spool.prepare() == .init(length: Int64(sound.count), fileExtension: "mp3"))
        #expect(try await content(of: spool) == sound)
        #expect(kept.withLock { $0 } == sound)
        #expect(ranges == ["bytes=0-"])
    }

    @Test(.timeLimit(.minutes(1)))
    func jumpsAheadWithoutWaitingForTheMiddle() async throws {
        transport.reply("GET", "/download/101", .init(type: "audio/mpeg", body: sound, pause: .milliseconds(20)))
        let spool = spool()
        let start = Int64(5_500_000)
        #expect(try await content(of: spool, from: start, count: 1000) == sound.subdata(in: 5_500_000..<5_501_000))
        #expect(ranges == ["bytes=0-", "bytes=5500000-"])
    }

    @Test(.timeLimit(.minutes(1)))
    func continuesAfterLostConnection() async throws {
        transport.reply("GET", "/download/101",
                        .init(type: "audio/mpeg", body: sound, breaksAfter: 1_000_000), .init(type: "audio/mpeg", body: sound))
        #expect(try await content(of: spool()) == sound)
        #expect(ranges == ["bytes=0-", "bytes=1000000-"])
    }

    @Test(.timeLimit(.minutes(1)))
    func playsFromServerWithoutRanges() async throws {
        transport.reply("GET", "/download/101",
                        .init(type: "audio/mpeg", body: sound, breaksAfter: 1_000_000, ignoresRange: true),
                        .init(type: "audio/mpeg", body: sound, ignoresRange: true))
        #expect(try await content(of: spool()) == sound)
        #expect(ranges.count == 2)
    }

    @Test(.timeLimit(.minutes(1)), arguments: [true, false])
    func readsOneEpisodeFromPackage(isDeflated: Bool) async throws {
        let archive = VaultTestArchive([
            .init(name: "Season 1/Episode 10.mp3", data: Data("ten".utf8)),
            .init(name: "Season 1/Episode 2.mp3", data: sound, isDeflated: isDeflated),
            .init(name: "Season 1/cover.jpg", data: Data("x".utf8)),
            .init(name: "Season 1/Episode 3.wma", data: Data("x".utf8)),
        ]).data()
        transport.reply("GET", "/download/101", .init(type: "application/zip", body: archive),
                        .init(type: "application/zip", body: archive, breaksAfter: 700_000), .init(type: "application/zip", body: archive))
        let package = try await client.package("101")
        #expect(package.entries.map(\.parts.stem) == ["Episode 2", "Episode 10"])
        #expect(package.skipped == 1)
        #expect(ranges == ["bytes=-262144"])

        let isKept = Mutex(false)
        let spool = spool(package.entries[0], of: package) { _, _ in isKept.withLock { $0 = true } }
        #expect(try await content(of: spool) == sound)
        #expect(isKept.withLock { $0 })
        #expect(ranges.count == 3)
    }

    @Test func noticesChangedPackage() async throws {
        let old = VaultTestArchive(files: ["1.mp3": "one"]).data()
        let new = VaultTestArchive(files: ["1.mp3": "one", "2.mp3": "two"]).data()
        transport.reply("GET", "/download/101", .init(type: "application/zip", body: old), .init(type: "application/zip", body: new))
        let package = try await client.package("101")
        await #expect(throws: VaultSpool.PackageChanged.self) { try await spool(package.entries[0], of: package).prepare() }
    }

    @Test func offersDownloadWhenPackageCannotBeRead() async throws {
        transport.reply("GET", "/download/101", .init(type: "application/zip", body: VaultTestArchive(files: ["1.mp3": "one"]).data(), ignoresRange: true))
        await #expect(throws: VaultError.cannotStream) { try await client.package("101") }
    }

    @Test func reportsFilmInsidePackage() async throws {
        transport.reply("GET", "/download/101", .init(type: "application/zip", body: VaultTestArchive(files: ["1.mp3": "one"]).data()))
        await #expect(throws: VaultError.severalRecordings) { try await spool().prepare() }
    }

    @Test(.timeLimit(.minutes(1)))
    func stopsWaitingWhenClosed() async throws {
        transport.reply("GET", "/download/101", .init(type: "audio/mpeg", body: sound, pause: .milliseconds(200)))
        let spool = spool()
        _ = try await spool.prepare()
        let last = Task { try await spool.read(at: 1_000_000, upTo: 10, order: 1) }
        try await Task.sleep(for: .milliseconds(50))
        await spool.close()
        await #expect(throws: CancellationError.self) { _ = try await last.value }
        #expect(FileManager.default.fileExists(atPath: spool.file.path) == false)
    }

    // MARK: Requests

    @Test func goesStraightToStorageAfterFirstRequest() async throws {
        let storage = "https://storage.example.com/file?signature=1"
        transport.reply("GET", "/download/101", .init(url: storage, type: "audio/mpeg", body: sound))
        transport.reply("GET", "/file", .init(type: "audio/mpeg", body: sound), .init(status: 403))
        let counted = Mutex(0)
        for expected in [1, 1, 2] {
            _ = try await client.open("101", .from(5)) { counted.withLock { $0 += 1 } }
            // The third answer refuses the old signature.
            #expect(counted.withLock { $0 } == expected)
        }
    }

    @Test func signsInOnceForTwoRequests() async throws {
        transport.reply("GET", "/download/101", .init(type: "audio/mpeg", body: sound))
        async let first = client.open("101", .from(0))
        async let second = client.open("101", .from(9))
        #expect(try await [first.start, second.start] == [0, 9])
        #expect(transport.requests.count { $0.httpMethod == "POST" } == 1)
    }

    @Test(arguments: [("bytes 0-0/10", true), ("bytes 5-4/10", false), ("bytes 0-10/10", false), ("bytes */10", false), (nil, false)])
    func readsContentRange(_ text: String?, _ isValid: Bool) {
        #expect((VaultByteRange.parse(text) != nil) == isValid)
    }

    // MARK: Network

    @Test(.timeLimit(.minutes(1)))
    func keepsRangeAcrossRedirect() async throws {
        let transport = VaultURLSessionTransport(protocols: [VaultURLProtocol.self])
        var request = URLRequest(url: URL(string: "https://vault-redirect.example/file")!)
        request.setValue("bytes=3-", forHTTPHeaderField: "Range")
        let (chunks, response) = try await transport.stream(for: request)
        #expect(response.url?.host() == "vault-storage.example")
        var data = Data()
        for try await chunk in chunks { data += chunk }
        #expect(String(decoding: data, as: UTF8.self) == "bytes=3-")
    }

    @Test(.timeLimit(.minutes(1)))
    func endsTransferThatNobodyReads() async throws {
        let transport = VaultURLSessionTransport(protocols: [VaultURLProtocol.self])
        do {
            let (chunks, _) = try await transport.stream(for: URLRequest(url: URL(string: "https://vault-endless.example/file")!))
            for try await _ in chunks { break }
        }
        while VaultURLProtocol.isStopped.withLock({ $0 }) == false { try await Task.sleep(for: .milliseconds(10)) }
    }
}

/// Answers with the range it was asked for, after a redirect or without an end.
final class VaultURLProtocol: URLProtocol {
    static let isStopped = Mutex(false)

    override class func canInit(with request: URLRequest) -> Bool { true }
    override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
    override func stopLoading() { if request.url?.host() == "vault-endless.example" { Self.isStopped.withLock { $0 = true } } }

    override func startLoading() {
        guard let url = request.url, let host = url.host() else { return }
        if host == "vault-redirect.example", let target = URL(string: "https://vault-storage.example/file"),
           let response = HTTPURLResponse(url: url, statusCode: 302, httpVersion: "HTTP/1.1", headerFields: ["Location": target.absoluteString]) {
            client?.urlProtocol(self, wasRedirectedTo: URLRequest(url: target), redirectResponse: response)
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocolDidFinishLoading(self)
            return
        }
        guard let response = HTTPURLResponse(url: url, statusCode: 206, httpVersion: "HTTP/1.1", headerFields: ["Content-Type": "audio/mpeg"]) else { return }
        client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
        client?.urlProtocol(self, didLoad: Data((request.value(forHTTPHeaderField: "Range") ?? "none").utf8))
        if host != "vault-endless.example" { client?.urlProtocolDidFinishLoading(self) }
    }
}
