import Foundation

/// The part of a remote file that a request asks for.
enum VaultByteRange: Equatable, Sendable {
    /// From a position to the end, or through the last wanted byte.
    case from(Int64, through: Int64? = nil)
    /// The last bytes of a file whose length is not known yet.
    case last(Int64)

    var header: String {
        switch self {
        case .from(let start, let end): "bytes=\(start)-\(end.map(String.init) ?? "")"
        case .last(let count): "bytes=-\(count)"
        }
    }

    /// Reads `bytes 0-99/1234`.
    static func parse(_ contentRange: String?) -> (range: ClosedRange<Int64>, total: Int64)? {
        guard let match = contentRange?.wholeMatch(of: /(?i)\s*bytes\s+(\d+)-(\d+)\/(\d+)\s*/),
              let start = Int64(match.1), let end = Int64(match.2), let total = Int64(match.3),
              start <= end, end < total else { return nil }
        return (start...end, total)
    }
}
