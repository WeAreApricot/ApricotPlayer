import Foundation
import Synchronization

/// Addresses found behind station playlists and MPEG-TS links, so a second
/// start needs no search. Kept only in memory, because they may hold a login.
final class StreamCache: Sendable {
    private let found = Mutex<[URL: URL]>([:])

    subscript(url: URL) -> URL? {
        get { found.withLock { $0[url] } }
        set { found.withLock { $0[url] = newValue } }
    }
}
