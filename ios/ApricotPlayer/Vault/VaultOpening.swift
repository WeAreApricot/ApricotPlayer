import Foundation

/// The answer to a request for media. Its content is still arriving.
struct VaultOpening: Sendable {
    typealias Chunks = AsyncThrowingStream<Data, any Error>

    /// Where the content begins. A server that ignores ranges always starts at zero.
    var start: Int64 = 0
    /// The length of the whole remote file, when the server tells it.
    var total: Int64?
    var isPartial = false
    /// AudioVault answers a request for everything with the whole file and says only here that parts work too.
    var acceptsRanges = false
    /// Changes when AudioVault replaces the file.
    var version: String?
    var suggestedName: String?
    var contentType: String?
    var chunks: Chunks
}
