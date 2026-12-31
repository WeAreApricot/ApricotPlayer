import Foundation

/// A ZIP reader for AudioVault season packages: stored and deflated files, including ZIP64.
struct VaultArchive {
    /// The list begins before the part of a remote package that is already here.
    struct Missing: Error { let start: Int64 }

    let entries: [VaultArchiveEntry]
    private let handle: FileHandle
    private let length: UInt64

    static func isArchive(_ file: URL) -> Bool {
        guard let handle = try? FileHandle(forReadingFrom: file) else { return false }
        defer { try? handle.close() }
        let magic = try? handle.read(upToCount: 4)
        return magic == Data([0x50, 0x4b, 0x03, 0x04])
    }

    init(_ file: URL) throws {
        handle = try FileHandle(forReadingFrom: file)
        length = try handle.seekToEnd()
        entries = try Self.readEntries(length: length) { [handle, length] offset, count in
            try Self.read(handle, at: offset, count: count, length: length)
        }
        try VaultArchiveEntry.validate(entries)
    }

    /// Writes one file and checks its size and CRC-32. `progress` gets the bytes written since the last call.
    func extract(_ entry: VaultArchiveEntry, to target: URL, progress: (UInt64) -> Void) throws {
        let header = try Self.read(handle, at: entry.headerOffset, count: Self.headerLength, length: length)
        let skipped = UInt64(try Self.contentOffset(in: header))
        let start = entry.headerOffset + skipped
        guard start <= length, entry.compressedSize <= length - start else { throw VaultError.damagedPackage }
        try handle.seek(toOffset: start)

        try Data().write(to: target)
        let output = try FileHandle(forWritingTo: target)
        defer { try? output.close() }
        let decoder = try VaultInflater(method: entry.method)
        var remaining = entry.compressedSize
        var written: UInt64 = 0
        while remaining > 0 {
            try Task.checkCancellation()
            let finished = try autoreleasepool {
                guard let input = try handle.read(upToCount: Int(min(remaining, 1024 * 1024))), input.isEmpty == false else {
                    throw VaultError.damagedPackage
                }
                remaining -= UInt64(input.count)
                return try decoder.decode(input) { chunk in
                    written += UInt64(chunk.count)
                    guard written <= entry.size else { throw VaultError.damagedPackage }
                    try output.write(contentsOf: chunk)
                    progress(UInt64(chunk.count))
                }
            }
            if finished { break }
        }
        guard written == entry.size, decoder.checksum == entry.crc else { throw VaultError.damagedPackage }
    }

    static let headerLength = 30

    /// Where the content of a file begins, counted from its own header.
    static func contentOffset(in header: Data) throws -> Int {
        guard header.count >= headerLength, header.integer(at: 0, as: UInt32.self) == 0x0403_4b50 else { throw VaultError.damagedPackage }
        return headerLength + Int(header.integer(at: 26, as: UInt16.self)) + Int(header.integer(at: 28, as: UInt16.self))
    }

    /// The name in a header that is here in full.
    static func name(in header: Data) -> String {
        let length = Int(header.integer(at: 26, as: UInt16.self))
        return name(Data(header.dropFirst(headerLength).prefix(length)), isUnicode: header.integer(at: 6, as: UInt16.self) & 0x800 != 0)
    }

    // MARK: Directory

    private static func read(_ handle: FileHandle, at offset: UInt64, count: Int, length: UInt64) throws -> Data {
        guard offset <= length, UInt64(count) <= length - offset else { throw VaultError.damagedPackage }
        try handle.seek(toOffset: offset)
        guard let data = try handle.read(upToCount: count), data.count == count else { throw VaultError.damagedPackage }
        return data
    }

    /// Finds the list of files. `read` returns exactly the bytes at an offset.
    static func readEntries(length: UInt64, read: (_ offset: UInt64, _ count: Int) throws -> Data) throws -> [VaultArchiveEntry] {
        guard length >= 22 else { throw VaultError.damagedPackage }
        // The end record can be followed by a comment of at most 65,535 bytes.
        let tailCount = Int(min(length, 65_535 + 22))
        let tailStart = length - UInt64(tailCount)
        let tail = try read(tailStart, tailCount)
        guard let end = stride(from: tailCount - 22, through: 0, by: -1)
            .first(where: { tail.integer(at: $0, as: UInt32.self) == 0x0605_4b50 }) else { throw VaultError.damagedPackage }

        var directoryEnd = tailStart + UInt64(end)
        var directorySize = UInt64(tail.integer(at: end + 12, as: UInt32.self))
        var directoryOffset = UInt64(tail.integer(at: end + 16, as: UInt32.self))
        if directoryEnd >= 76 {
            let locator = try read(directoryEnd - 20, 20)
            if locator.integer(at: 0, as: UInt32.self) == 0x0706_4b50 {
                directoryEnd -= 76
                let record = try read(directoryEnd, 56)
                guard record.integer(at: 0, as: UInt32.self) == 0x0606_4b50 else { throw VaultError.damagedPackage }
                directorySize = record.integer(at: 40, as: UInt64.self)
                directoryOffset = record.integer(at: 48, as: UInt64.self)
            }
        }
        // Data placed before the archive moves every stored offset by the same amount.
        guard directorySize <= 64 * 1024 * 1024,
              directorySize <= directoryEnd,
              directoryOffset <= directoryEnd - directorySize else { throw VaultError.damagedPackage }
        let start = directoryEnd - directorySize
        let shift = start - directoryOffset
        let directory = try read(start, Int(directorySize))
        return try parse(directory, shift: shift)
    }

    private static func parse(_ directory: Data, shift: UInt64) throws -> [VaultArchiveEntry] {
        var entries: [VaultArchiveEntry] = []
        var position = 0
        while position < directory.count {
            guard directory.count - position >= 46,
                  directory.integer(at: position, as: UInt32.self) == 0x0201_4b50,
                  entries.count < VaultLimits.entries else { throw VaultError.damagedPackage }
            let nameStart = position + 46
            let extraStart = nameStart + Int(directory.integer(at: position + 28, as: UInt16.self))
            let extraEnd = extraStart + Int(directory.integer(at: position + 30, as: UInt16.self))
            let next = extraEnd + Int(directory.integer(at: position + 32, as: UInt16.self))
            guard next <= directory.count else { throw VaultError.damagedPackage }

            let flags = directory.integer(at: position + 8, as: UInt16.self)
            let rawName = directory.subdata(in: (directory.startIndex + nameStart)..<(directory.startIndex + extraStart))
            var entry = VaultArchiveEntry(
                name: name(rawName, isUnicode: flags & 0x800 != 0),
                flags: flags,
                method: directory.integer(at: position + 10, as: UInt16.self),
                crc: directory.integer(at: position + 16, as: UInt32.self),
                compressedSize: UInt64(directory.integer(at: position + 20, as: UInt32.self)),
                size: UInt64(directory.integer(at: position + 24, as: UInt32.self)),
                headerOffset: UInt64(directory.integer(at: position + 42, as: UInt32.self)),
                externalAttributes: directory.integer(at: position + 38, as: UInt32.self)
            )
            try applyLargeSizes(to: &entry, from: directory, range: extraStart..<extraEnd)
            let (offset, overflow) = entry.headerOffset.addingReportingOverflow(shift)
            guard overflow == false else { throw VaultError.damagedPackage }
            entry.headerOffset = offset
            entries.append(entry)
            position = next
        }
        return entries
    }

    /// ZIP64 keeps the values that do not fit into 32 bits in an extra field, always in this order.
    private static func applyLargeSizes(to entry: inout VaultArchiveEntry, from data: Data, range: Range<Int>) throws {
        var position = range.lowerBound
        while range.upperBound - position >= 4 {
            let kind = data.integer(at: position, as: UInt16.self)
            var field = position + 4
            let end = field + Int(data.integer(at: position + 2, as: UInt16.self))
            guard end <= range.upperBound else { throw VaultError.damagedPackage }
            if kind == 1 {
                for path in [\VaultArchiveEntry.size, \.compressedSize, \.headerOffset]
                where entry[keyPath: path] == UInt64(UInt32.max) {
                    guard end - field >= 8 else { throw VaultError.damagedPackage }
                    entry[keyPath: path] = data.integer(at: field, as: UInt64.self)
                    field += 8
                }
            }
            position = end
        }
    }

    private static func name(_ data: Data, isUnicode: Bool) -> String {
        // Many packages hold UTF-8 names without the flag. Code page 437 is the ZIP default.
        if let name = String(data: data, encoding: .utf8) { return name }
        guard isUnicode == false else { return String(decoding: data, as: UTF8.self) }
        let encoding = CFStringConvertEncodingToNSStringEncoding(CFStringEncoding(CFStringEncodings.dosLatinUS.rawValue))
        return String(data: data, encoding: String.Encoding(rawValue: encoding)) ?? String(decoding: data, as: UTF8.self)
    }
}

private extension Data {
    /// A little-endian integer. The caller checks the bounds.
    func integer<T: FixedWidthInteger>(at offset: Int, as type: T.Type) -> T {
        withUnsafeBytes { T(littleEndian: $0.loadUnaligned(fromByteOffset: offset, as: T.self)) }
    }
}
