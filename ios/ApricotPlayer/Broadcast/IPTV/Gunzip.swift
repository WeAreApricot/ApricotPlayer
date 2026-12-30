import Compression
import Foundation

/// Opens a gzip file, as guides are often packed, up to a size limit.
enum Gunzip {
    static func isPacked(_ data: Data) -> Bool {
        data.starts(with: [0x1F, 0x8B])
    }

    static func unpack(_ data: Data, limit: Int) throws -> Data {
        let bytes = [UInt8](data)
        guard bytes.count > 18, bytes[2] == 8 else { throw IPTVError.guideInvalid }
        let flags = bytes[3]
        var position = 10
        if flags & 4 != 0 {
            position += 2 + Int(bytes[10]) + Int(bytes[11]) << 8
        }
        for flag: UInt8 in [8, 16] where flags & flag != 0 {
            guard position < bytes.count, let end = bytes[position...].firstIndex(of: 0) else { throw IPTVError.guideInvalid }
            position = end + 1
        }
        if flags & 2 != 0 { position += 2 }
        guard position < bytes.count - 8 else { throw IPTVError.guideInvalid }
        let packed = Data(bytes[position..<(bytes.count - 8)])
        var output = Data()
        var offset = 0
        do {
            let filter = try InputFilter<Data>(.decompress, using: .zlib) { count in
                guard offset < packed.count else { return nil }
                defer { offset += count }
                return packed.subdata(in: offset..<min(offset + count, packed.count))
            }
            while let chunk = try filter.readData(ofLength: 262_144), !chunk.isEmpty {
                output.append(chunk)
                guard output.count <= limit else { throw IPTVError.guideTooLarge }
            }
        } catch let error as IPTVError {
            throw error
        } catch {
            throw IPTVError.guideInvalid
        }
        // The last four bytes are the length; a cut download does not match.
        let length = bytes.suffix(4).enumerated().reduce(0) { $0 + Int($1.element) << (8 * $1.offset) }
        guard output.count % (1 << 32) == length else { throw IPTVError.guideInvalid }
        return output
    }
}
