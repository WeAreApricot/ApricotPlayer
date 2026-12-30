import Foundation

/// Turns the private reference of a track into its stream, only for playing.
/// The result must not be saved, shared or logged.
@MainActor
enum IPTVResolver {
    /// Whether the address of the track is a reference of Radio or IPTV.
    static func handles(_ track: Track) -> Bool {
        track.url.scheme == BroadcastReference.scheme
    }

    /// The stream without using the network, or `nil` when the source or the
    /// channel is gone, the login is locked or a portal must be asked first.
    static func resolve(_ track: Track) -> URL? {
        guard handles(track) else { return nil }
        if case .station(let id) = BroadcastReference(track.url) { return RadioStore.shared.privateStream(id: id) }
        return try? IPTVStore.shared.stream(for: track.url)
    }

    /// Asks a Stalker portal for a fresh link, which `resolve` then returns
    /// for ten minutes. For other tracks it only explains why one cannot play.
    @discardableResult
    static func prepare(_ track: Track) async throws -> URL {
        if case .station(let id) = BroadcastReference(track.url) {
            guard let url = RadioStore.shared.privateStream(id: id) else { throw RadioError.unreadableStation }
            return url
        }
        return try await IPTVStore.shared.prepare(track.url)
    }
}
