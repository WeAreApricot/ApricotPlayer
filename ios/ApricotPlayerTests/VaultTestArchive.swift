import Foundation
import zlib

/// Builds small ZIP packages, including broken ones.
struct VaultTestArchive {
    struct Member {
        var name: String
        var data: Data
        var isDeflated = true
        var crc: UInt32?
        var flags: UInt16 = 0x800
        var attributes: UInt32 = 0
        var size: UInt32?
    }

    var members: [Member]
    var prefix = Data()
    var comment = Data()
    var isLarge = false

    init(_ members: [Member]) { self.members = members }

    init(files: KeyValuePairs<String, String>) {
        members = files.map { Member(name: $0.key, data: Data($0.value.utf8)) }
    }

    func data() -> Data {
        var body = Data()
        var directory = Data()
        for member in members {
            let packed = member.isDeflated ? Self.deflated(member.data) : member.data
            let crc = member.crc ?? member.data.withUnsafeBytes {
                UInt32(crc32(0, $0.bindMemory(to: UInt8.self).baseAddress, uInt($0.count)))
            }
            let size = member.size ?? UInt32(member.data.count)
            let method: UInt16 = member.isDeflated ? 8 : 0
            let name = Data(member.name.utf8)
            let offset = UInt32(body.count)
            var extra = Data()
            if isLarge {
                extra.add(UInt16(1)); extra.add(UInt16(24))
                extra.add(UInt64(size)); extra.add(UInt64(packed.count)); extra.add(UInt64(offset))
            }

            body.add(UInt32(0x0403_4b50)); body.add(UInt16(20)); body.add(member.flags); body.add(method); body.add(UInt32(0))
            body.add(crc); body.add(UInt32(packed.count)); body.add(size); body.add(UInt16(name.count)); body.add(UInt16(0))
            body += name + packed

            directory.add(UInt32(0x0201_4b50)); directory.add(UInt16(20)); directory.add(UInt16(20))
            directory.add(member.flags); directory.add(method); directory.add(UInt32(0)); directory.add(crc)
            directory.add(isLarge ? UInt32.max : UInt32(packed.count))
            directory.add(isLarge ? UInt32.max : size)
            directory.add(UInt16(name.count)); directory.add(UInt16(extra.count)); directory.add(UInt16(0))
            directory.add(UInt16(0)); directory.add(UInt16(0)); directory.add(member.attributes)
            directory.add(isLarge ? UInt32.max : offset)
            directory += name + extra
        }
        var result = prefix + body + directory
        if isLarge {
            let start = UInt64(body.count + directory.count)
            result.add(UInt32(0x0606_4b50)); result.add(UInt64(44)); result.add(UInt16(45)); result.add(UInt16(45))
            result.add(UInt64(0)); result.add(UInt64(members.count)); result.add(UInt64(members.count))
            result.add(UInt64(directory.count)); result.add(UInt64(body.count))
            result.add(UInt32(0x0706_4b50)); result.add(UInt32(0)); result.add(start); result.add(UInt32(1))
        }
        result.add(UInt32(0x0605_4b50)); result.add(UInt32(0))
        result.add(UInt16(members.count)); result.add(UInt16(members.count))
        result.add(isLarge ? UInt32.max : UInt32(directory.count))
        result.add(isLarge ? UInt32.max : UInt32(body.count))
        result.add(UInt16(comment.count))
        return result + comment
    }

    private static func deflated(_ data: Data) -> Data {
        // Foundation's zlib algorithm writes raw deflate data, which is what ZIP stores.
        ((try? (data as NSData).compressed(using: .zlib)) ?? NSData()) as Data
    }
}

private extension Data {
    mutating func add<T: FixedWidthInteger>(_ value: T) {
        Swift.withUnsafeBytes(of: value.littleEndian) { append(contentsOf: $0) }
    }
}
