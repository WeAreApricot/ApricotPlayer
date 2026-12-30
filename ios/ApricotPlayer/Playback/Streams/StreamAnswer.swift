import Foundation

/// The beginning of a server's answer.
struct StreamAnswer: Sendable {
    /// Where the redirects ended.
    var url: URL
    var status: Int
    var contentType: String
    var head: Data

    var isGood: Bool { (200..<300).contains(status) }
    var format: StreamFormat { StreamFormat(contentType: contentType, head: head) }
    var text: String { String(decoding: head, as: UTF8.self) }
}
