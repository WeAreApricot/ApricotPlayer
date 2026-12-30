import Foundation
import zlib

/// Keeps one recording in a file while it arrives, so the player can already read what is here.
///
/// AudioVault counts requests, so a single connection brings the recording from start to end. Another one opens only for
/// a jump far ahead and after a lost connection. A file compressed inside a package has no such shortcut:
/// a jump ahead waits until the connection gets there.
actor VaultSpool {
    typealias Open = @Sendable (VaultByteRange) async throws -> VaultOpening

    struct Info: Equatable, Sendable {
        let length: Int64
        let fileExtension: String
    }

    /// A film that was not heard to its end, with the pieces that are already here.
    struct Partial: Codable, Sendable {
        let length: Int64
        let fileExtension: String
        let version: String?
        let filled: [Range<Int64>]
    }

    /// Fails when the package is no longer the one whose list was read.
    struct PackageChanged: Error {}

    private struct Waiter {
        let offset: Int64
        let order: Int
        let continuation: CheckedContinuation<Void, any Error>
    }

    nonisolated let file: URL
    private let entry: VaultArchiveEntry?
    private let package: (length: Int64, version: String?)?
    private let open: Open
    private let completed: @Sendable (URL, Info) -> Void
    private let interrupted: @Sendable (URL, Partial) -> Void

    private(set) var info: Info?
    private var filled = RangeSet<Int64>()
    private var writer: FileHandle?
    private var reader: FileHandle?

    /// The place in the recording that arrives next.
    private var position: Int64 = 0
    /// Compressed bytes already used, where a new connection continues.
    private var consumed: Int64 = 0
    /// The place in the package where the content of the file begins.
    private var contentStart: Int64?
    private var inflater: VaultInflater?
    /// True when a connection can only continue, not begin at a chosen place.
    private var isSequential: Bool
    private var transfer: Task<Void, Never>?
    private var transferID = 0
    private var attempts = 0
    private var reconnects = 0
    private static let maximumReconnects = 8
    /// About three seconds of transfer, which is less than another request costs.
    private static let longRun: Int64 = 20_000_000
    /// Another file has the same address now.
    private var isStale = false
    private var isComplete = false
    private var version: String?
    private var speed = 0.0
    private var waiters: [UUID: Waiter] = [:]
    private var latestRead = (order: 0, time: ContinuousClock.now)
    private var recheck: Task<Void, Never>?
    private var recheckOrder = 0
    private var isClosed = false

    /// - Parameter entry: A file inside a package of the given length. Without it the whole remote file is the recording.
    /// - Parameter partial: What an earlier spool left in the same file.
    init(
        file: URL, entry: VaultArchiveEntry? = nil, package: (length: Int64, version: String?)? = nil, partial: Partial? = nil, open: @escaping Open,
        completed: @escaping @Sendable (URL, Info) -> Void = { _, _ in },
        interrupted: @escaping @Sendable (URL, Partial) -> Void = { file, _ in try? FileManager.default.removeItem(at: file) }
    ) {
        self.file = file
        self.entry = entry
        self.package = package
        self.open = open
        self.completed = completed
        self.interrupted = interrupted
        isSequential = entry.map { $0.method != 0 } ?? false
        if let partial, let writer = try? FileHandle(forWritingTo: file), let reader = try? FileHandle(forReadingFrom: file) {
            self.writer = writer
            self.reader = reader
            info = Info(length: partial.length, fileExtension: partial.fileExtension)
            version = partial.version
            for range in partial.filled { filled.insert(contentsOf: range) }
        }
    }

    deinit {
        transfer?.cancel()
        try? FileManager.default.removeItem(at: file)
    }

    /// Stops the transfer. An unfinished film waits for the next time, everything else goes away.
    func close() {
        guard isClosed == false else { return }
        isClosed = true
        transfer?.cancel()
        transfer = nil
        failWaiters(CancellationError())
        try? writer?.close()
        try? reader?.close()
        writer = nil
        reader = nil
        recheck?.cancel()
        if let info, entry == nil, isSequential == false, isStale == false, isComplete == false, filled.isEmpty == false {
            interrupted(file, Partial(length: info.length, fileExtension: info.fileExtension, version: version, filled: Array(filled.ranges)))
        } else {
            try? FileManager.default.removeItem(at: file)
        }
    }

    // MARK: Reading

    /// Opens the connection and waits until the length and the format are known.
    func prepare() async throws -> Info {
        while true {
            if let info { return info }
            try await wait(for: 0, order: 0)
        }
    }

    /// At least one byte from the given place, as soon as it is here. Empty at the end.
    /// - Parameter order: The newest request of the player shows where the listener is, so it goes first.
    func read(at offset: Int64, upTo count: Int, order: Int) async throws -> Data {
        let info = try await prepare()
        guard offset < info.length else { return Data() }
        if order >= latestRead.order { latestRead = (order, .now) }
        while filled.contains(offset) == false {
            try await wait(for: offset, order: order)
        }
        guard let range = filled.ranges.first(where: { $0.contains(offset) }), let reader else { throw CancellationError() }
        try reader.seek(toOffset: UInt64(offset))
        guard let data = try reader.read(upToCount: Int(min(Int64(count), range.upperBound - offset))), data.isEmpty == false else {
            throw VaultError.invalidPage
        }
        return data
    }

    private func wait(for offset: Int64, order: Int) async throws {
        try Task.checkCancellation()
        guard isClosed == false else { throw CancellationError() }
        let id = UUID()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiters[id] = Waiter(offset: offset, order: order, continuation: continuation)
                steer()
            }
        } onCancel: {
            Task { await self.forget(id) }
        }
    }

    private func forget(_ id: UUID) {
        waiters.removeValue(forKey: id)?.continuation.resume(throwing: CancellationError())
        steer()
    }

    private func failWaiters(_ error: any Error) {
        let waiting = waiters.values
        waiters = [:]
        for waiter in waiting { waiter.continuation.resume(throwing: error) }
    }

    private func wakeWaiters() {
        for (id, waiter) in waiters where filled.contains(waiter.offset) {
            waiters[id] = nil
            waiter.continuation.resume()
        }
        steer()
    }

    // MARK: Transfer

    /// Sends the connection to where it is needed most.
    /// - Parameter isSettled: The same request was still waiting after a short pause.
    private func steer(isSettled: Bool = false) {
        guard isClosed == false, let waiter = waiters.values.max(by: { $0.order < $1.order }) else { return }
        // After a jump the player asks for two neighbouring pieces at once. The connection begins at the first of them.
        let target = waiters.values.map(\.offset).filter { $0 <= waiter.offset && waiter.offset - $0 <= 2_000_000 }.min() ?? waiter.offset
        if transfer != nil {
            let isOnTheWay = position <= target && (isSequential || Double(target - position) <= max(speed * 5, 2_000_000))
            // A lone connection that can only continue gets there sooner or later.
            if isOnTheWay || isSequential || info == nil { return }
            // A newer request asks for its next piece in a moment. Only when it is really done may an older one take over.
            if waiter.order < latestRead.order, ContinuousClock.now - latestRead.time < .seconds(1) {
                steerLater(.seconds(1), for: waiter.order)
                return
            }
        }
        // Several quick jumps, or an opening followed by a jump to the saved position, need only one connection.
        if info != nil, isSequential == false, isSettled == false {
            steerLater(.milliseconds(400), for: waiter.order)
            return
        }
        guard reconnects <= Self.maximumReconnects else {
            failWaiters(URLError(.networkConnectionLost))
            return
        }
        start(at: isSequential || info == nil ? position : target)
    }

    private func steerLater(_ pause: Duration, for order: Int) {
        guard recheck == nil || recheckOrder != order else { return }
        recheck?.cancel()
        recheckOrder = order
        recheck = Task { [weak self] in
            do { try await Task.sleep(for: pause) } catch { return }
            await self?.steerAgain(for: order)
        }
    }

    private func steerAgain(for order: Int) {
        guard recheckOrder == order else { return }
        recheck = nil
        steer(isSettled: waiters.values.map(\.order).max() == order)
    }

    private func start(at offset: Int64) {
        transfer?.cancel()
        transferID += 1
        position = offset
        attempts = 0
        let id = transferID
        transfer = Task { [weak self] in
            while let from = await self?.beginAttempt(id) {
                do {
                    guard let opening = try await self?.connect(from, id: id) else { return }
                    for try await chunk in opening.chunks {
                        guard let self, try await receive(chunk, id: id) else { return }
                    }
                    try Task.checkCancellation()
                    // The connection ended too early, otherwise the last piece would have finished the transfer.
                    throw URLError(.networkConnectionLost)
                } catch {
                    guard let self else { return }
                    guard let pause = await pauseBeforeRetry(after: error, id: id) else { return }
                    try? await Task.sleep(for: pause)
                }
            }
        }
    }

    private func beginAttempt(_ id: Int) -> Int64? {
        id == transferID && isClosed == false && Task.isCancelled == false ? position : nil
    }

    /// `nil` ends the transfer. Without anybody waiting the next request of the player opens a new connection.
    private func pauseBeforeRetry(after error: any Error, id: Int) -> Duration? {
        guard id == transferID, Task.isCancelled == false else { return nil }
        attempts += 1
        reconnects += 1
        // Without a connection at the very start the listener should hear that at once.
        let isTransient = error is URLError && VaultError.isCancellation(error) == false && (info != nil || VaultError.neverArrived(error) == false)
        // Every reconnection can count as a download, so a bad network must not use up the day.
        if isTransient, attempts <= 3, reconnects <= Self.maximumReconnects, waiters.isEmpty == false { return .seconds(1 << (attempts - 1)) }
        transfer = nil
        if waiters.isEmpty == false {
            failWaiters(error)
        }
        return nil
    }

    /// Everything about one connection that is needed to use its bytes.
    private struct Connection {
        var skip: Int64 = 0
        var header: Data?
        var began = ContinuousClock.now
        var received: Int64 = 0
    }

    private var connection = Connection()

    private func connect(_ offset: Int64, id: Int) async throws -> VaultOpening {
        guard id == transferID, Task.isCancelled == false else { throw CancellationError() }
        let range: VaultByteRange
        if let entry {
            let content = isSequential ? consumed : offset
            if let contentStart {
                range = .from(contentStart + content, through: contentStart + Int64(entry.compressedSize) - 1)
            } else {
                // The header of the file is read on the way. It can be a little longer than the list says.
                let header = Int64(entry.headerOffset)
                let end = header + Int64(VaultArchive.headerLength + entry.name.utf8.count + 4096) + Int64(entry.compressedSize)
                range = .from(header, through: min(end, (package?.length ?? .max) - 1))
            }
        } else {
            range = .from(offset)
        }
        let opening = try await open(range)
        guard id == transferID, Task.isCancelled == false else { throw CancellationError() }
        guard case .from(let wanted, _) = range else { return opening }
        connection = Connection()
        if entry != nil {
            if let package {
                if let total = opening.total, total != package.length { throw PackageChanged() }
                if let version = package.version, opening.version != version { throw PackageChanged() }
            }
            guard opening.start == wanted else { throw VaultError.cannotStream }
            if contentStart == nil { connection.header = Data() }
        } else {
            isSequential = opening.acceptsRanges == false
            if let info, opening.total != info.length || opening.version != version {
                isStale = true
                throw VaultError.invalidPage
            }
            version = opening.version
            guard opening.start <= wanted else { throw VaultError.cannotStream }
            connection.skip = wanted - opening.start
            if info == nil { proposed = (opening.total, opening.suggestedName, opening.contentType) }
        }
        return opening
    }

    /// What the server says about the file. The first bytes complete it.
    private var proposed: (length: Int64?, name: String?, type: String?)

    /// Returns `false` when this connection has nothing more to bring.
    private func receive(_ chunk: Data, id: Int) throws -> Bool {
        guard id == transferID, isClosed == false, Task.isCancelled == false else { return false }
        var chunk = chunk
        connection.received += Int64(chunk.count)
        let seconds = max((ContinuousClock.now - connection.began) / .seconds(1), 0.25)
        speed = Double(connection.received) / seconds

        if connection.skip > 0 {
            let skipped = min(connection.skip, Int64(chunk.count))
            connection.skip -= skipped
            chunk = Data(chunk.dropFirst(Int(skipped)))
        }
        if let header = connection.header {
            chunk = header + chunk
            guard chunk.count >= VaultArchive.headerLength else {
                connection.header = chunk
                return true
            }
            let content = try VaultArchive.contentOffset(in: chunk)
            guard chunk.count >= content else {
                connection.header = chunk
                return true
            }
            guard entry.map({ VaultArchive.name(in: chunk) == $0.name }) ?? true else { throw PackageChanged() }
            connection.header = nil
            contentStart = Int64(entry?.headerOffset ?? 0) + Int64(content)
            chunk = Data(chunk.dropFirst(content))
        }
        guard chunk.isEmpty == false || entry?.size == 0 else { return true }
        if info == nil { try describe(chunk) }
        guard let info else { return false }

        if let entry, isSequential {
            chunk = Data(chunk.prefix(Int(clamping: Int64(entry.compressedSize) - consumed)))
            consumed += Int64(chunk.count)
            if inflater == nil { inflater = try VaultInflater(method: entry.method) }
            let isFinished = try inflater?.decode(chunk) { try store($0, of: info) } ?? true
            if isFinished || consumed >= Int64(entry.compressedSize), position < info.length { throw VaultError.damagedPackage }
        } else {
            try store(chunk, of: info)
        }
        wakeWaiters()
        // Waking somebody can send the connection elsewhere.
        guard id == transferID else { return false }
        guard position < info.length, isRestHere(info) == false else {
            transfer = nil
            finish(info)
            steer()
            return false
        }
        return true
    }

    /// A short piece from an earlier connection is read again, because stopping would need another request after it.
    private func isRestHere(_ info: Info) -> Bool {
        guard let run = filled.ranges.first(where: { $0.contains(position) }) else { return false }
        return run.upperBound == info.length || run.upperBound - position > Self.longRun
    }

    private func store(_ data: Data, of info: Info) throws {
        guard let writer else { throw CancellationError() }
        if entry != nil, isSequential, Int64(data.count) > info.length - position { throw VaultError.damagedPackage }
        let data = data.prefix(Int(clamping: info.length - position))
        guard data.isEmpty == false else { return }
        try writer.seek(toOffset: UInt64(position))
        try writer.write(contentsOf: data)
        let end = position + Int64(data.count)
        filled.insert(contentsOf: position..<end)
        position = end
        attempts = 0
    }

    private func describe(_ start: Data) throws {
        let found: Info
        if let entry {
            found = Info(length: Int64(entry.size), fileExtension: entry.parts.fileExtension)
        } else {
            guard start.starts(with: [0x50, 0x4b, 0x03, 0x04]) == false else { throw VaultError.severalRecordings }
            guard let fileExtension = VaultAudioFormat.fileExtension(name: proposed.name, contentType: proposed.type)
                ?? VaultAudioFormat.fileExtension(start: start) else { throw VaultError.notAudio }
            guard VaultAudioFormat.isPlayable(fileExtension) else { throw VaultError.unsupportedAudio }
            // The player needs the length before it starts.
            guard let length = proposed.length else { throw VaultError.cannotStream }
            found = Info(length: length, fileExtension: fileExtension)
        }
        guard VaultLimits.hasSpace(for: found.length) else { throw VaultError.notEnoughSpace }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data().write(to: file)
        writer = try FileHandle(forWritingTo: file)
        reader = try FileHandle(forReadingFrom: file)
        info = found
        // Whoever waited for the description checks again.
        let waiting = waiters.filter { $0.value.offset == 0 }
        for (id, waiter) in waiting {
            waiters[id] = nil
            waiter.continuation.resume()
        }
    }

    /// Keeps a complete and correct recording for the next time.
    private func finish(_ info: Info) {
        guard isComplete == false, filled.contains(0), filled.ranges.first?.upperBound == info.length else { return }
        if let entry {
            guard let checksum = try? Self.checksum(of: file), checksum == entry.crc else { return }
        }
        isComplete = true
        completed(file, info)
    }

    private static func checksum(of file: URL) throws -> UInt32 {
        let handle = try FileHandle(forReadingFrom: file)
        defer { try? handle.close() }
        var checksum = uLong(0)
        while let data = try handle.read(upToCount: 1024 * 1024), data.isEmpty == false {
            checksum = data.withUnsafeBytes { crc32(checksum, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count)) }
        }
        return UInt32(checksum)
    }
}
