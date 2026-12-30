import Foundation

/// Writes the sound of a station to a file just as the server sends it.
struct StreamCapture: Sendable {
    /// Left free for the system and the library.
    static let reservedCapacity: Int64 = 200_000_000
    private static let blockSize = 32 * 1024

    var session = URLSession(configuration: .ephemeral)
    var freeSpace: @Sendable () -> Int64? = {
        try? URL.homeDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey]).volumeAvailableCapacityForImportantUsage
    }

    /// The file type of a stream, or `nil` when its parts cannot simply be joined.
    static func fileExtension(contentType: String, head: Data) -> String? {
        switch contentType.lowercased().split(separator: ";").first.map({ String($0).trimmed }) ?? "" {
        case "audio/mpeg", "audio/mp3", "audio/mpeg3", "audio/x-mpeg": return "mp3"
        case "audio/aac", "audio/aacp", "audio/x-aac": return "aac"
        default: break
        }
        guard StreamFormat(contentType: contentType, head: head) == .other else { return nil }
        let bytes = [UInt8](head.prefix(3))
        guard bytes.count == 3 else { return nil }
        if bytes == Array("ID3".utf8) { return "mp3" }
        guard bytes[0] == 0xFF, bytes[1] & 0xE0 == 0xE0 else { return nil }
        // The layer bits are zero only in ADTS, the frames of AAC.
        return bytes[1] & 0x06 == 0 ? "aac" : "mp3"
    }

    /// Records until cancelled. A dropped connection continues in the same file,
    /// because frames of MP3 and AAC stand alone.
    /// - Parameter started: Called with the file when the first sound is saved.
    @concurrent
    func record(_ stream: StreamRequest, into folder: URL, started: @escaping @Sendable (URL) async -> Void) async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var output: (url: URL, handle: FileHandle)?
        defer { try? output?.handle.close() }
        var failures = 0
        while true {
            let before = ContinuousClock.now
            do {
                try await read(stream) { block, type in
                    if output == nil {
                        guard let kind = Self.fileExtension(contentType: type, head: block) else { throw StreamRecordingError.unsupported }
                        let url = folder.appending(path: "\(UUID().uuidString).\(kind)")
                        guard FileManager.default.createFile(atPath: url.path(percentEncoded: false), contents: nil) else {
                            throw StreamRecordingError.cannotSave
                        }
                        output = (url, try FileHandle(forWritingTo: url))
                        try output?.handle.write(contentsOf: block)
                        await started(url)
                        return
                    }
                    guard freeSpace().map({ $0 > Self.reservedCapacity }) ?? true else { throw StreamRecordingError.notEnoughSpace }
                    do { try output?.handle.write(contentsOf: block) } catch { throw StreamRecordingError.cannotSave }
                }
            } catch let error as StreamRecordingError where error != .connection {
                throw error
            } catch {
                try Task.checkCancellation()
            }
            // Only a connection that lasted earns new attempts.
            failures = ContinuousClock.now - before > .seconds(30) ? 1 : failures + 1
            guard failures <= 4, output != nil else { throw StreamRecordingError.connection }
            try await Task.sleep(for: .seconds(1 << failures))
        }
    }

    private func read(_ stream: StreamRequest, block: (Data, String) async throws -> Void) async throws {
        guard stream.rule.permits(stream.url) else { throw StreamRecordingError.connection }
        var request = BroadcastHTTP.request(stream.url, timeout: 20)
        if let agent = stream.userAgent { request.setValue(agent, forHTTPHeaderField: "User-Agent") }
        let (bytes, response) = try await session.bytes(for: request, delegate: RedirectGuard(rule: stream.rule))
        guard let http = response as? HTTPURLResponse, (200..<300).contains(http.statusCode) else { throw StreamRecordingError.connection }
        let type = http.value(forHTTPHeaderField: "Content-Type") ?? ""
        if StreamFormat(contentType: type, head: Data()) == .webPage || type.lowercased().contains("mpegurl") { throw StreamRecordingError.unsupported }
        var data = Data()
        data.reserveCapacity(Self.blockSize)
        for try await byte in bytes {
            data.append(byte)
            guard data.count == Self.blockSize else { continue }
            try Task.checkCancellation()
            try await block(data, type)
            data.removeAll(keepingCapacity: true)
        }
        if !data.isEmpty { try await block(data, type) }
    }
}
