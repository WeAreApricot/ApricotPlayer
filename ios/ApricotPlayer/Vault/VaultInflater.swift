import Foundation
import zlib

/// Decodes one ZIP member in pieces with the system zlib and keeps its CRC-32.
final class VaultInflater {
    private(set) var checksum: UInt32 = 0
    private let isDeflated: Bool
    // zlib remembers the address of its stream, so it must not move.
    private let stream: UnsafeMutablePointer<z_stream>

    init(method: UInt16) throws {
        guard method == 0 || method == 8 else { throw VaultError.damagedPackage }
        isDeflated = method == 8
        stream = .allocate(capacity: 1)
        stream.initialize(to: z_stream())
        if isDeflated {
            // Negative window bits select raw deflate data without a zlib header.
            guard inflateInit2_(stream, -MAX_WBITS, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
                throw VaultError.damagedPackage
            }
        }
    }

    deinit {
        if isDeflated { inflateEnd(stream) }
        stream.deinitialize(count: 1)
        stream.deallocate()
    }

    /// Returns true after the last piece of deflated data.
    func decode(_ input: Data, write: (Data) throws -> Void) throws -> Bool {
        guard isDeflated else {
            update(input)
            try write(input)
            return false
        }
        var source = [UInt8](input)
        var output = [UInt8](repeating: 0, count: 256 * 1024)
        return try source.withUnsafeMutableBufferPointer { source in
            stream.pointee.next_in = source.baseAddress
            stream.pointee.avail_in = UInt32(source.count)
            while true {
                let (status, count) = output.withUnsafeMutableBufferPointer { buffer in
                    stream.pointee.next_out = buffer.baseAddress
                    stream.pointee.avail_out = UInt32(buffer.count)
                    let status = inflate(stream, Z_NO_FLUSH)
                    return (status, buffer.count - Int(stream.pointee.avail_out))
                }
                guard status == Z_OK || status == Z_STREAM_END || status == Z_BUF_ERROR else {
                    throw VaultError.damagedPackage
                }
                if count > 0 {
                    let chunk = Data(output[..<count])
                    update(chunk)
                    try write(chunk)
                }
                if status == Z_STREAM_END { return true }
                // A partly filled buffer means that zlib needs more input.
                if count < output.count { return false }
            }
        }
    }

    private func update(_ data: Data) {
        checksum = data.withUnsafeBytes { bytes in
            UInt32(crc32(uLong(checksum), bytes.bindMemory(to: UInt8.self).baseAddress, uInt(bytes.count)))
        }
    }
}
