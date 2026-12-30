import Foundation

/// Turns the private reference of a track into its stream, only for playing.
/// The result must not be saved, shared or logged.
@MainActor
enum IPTVResolver {
    /// Whether the address of the track is a reference of Radio or IPTV.
    static func handles(_ track: Track) -> Bool {
        track.url.scheme == BroadcastReference.scheme
    }

    /// The stream without using the network, with the rule for its login.
    static func request(_ track: Track) throws -> StreamRequest {
        if case .station(let id) = BroadcastReference(track.url) { return try RadioStore.shared.privateStream(id: id) }
        return try IPTVStore.shared.stream(for: track.url)
    }

    /// The address alone, or `nil` when the source or the channel is gone, the
    /// login is locked, HTTP is not confirmed or a portal must be asked first.
    static func resolve(_ track: Track) -> URL? {
        guard handles(track), !needsPreparation(track) else { return nil }
        return try? request(track).url
    }

    static func needsPreparation(_ track: Track) -> Bool {
        handles(track) && IPTVStore.shared.needsPreparation(track.url)
    }

    /// Asks a Stalker portal for a fresh link, which `request` then returns for
    /// ten minutes. For other tracks it only explains why one cannot play.
    @discardableResult
    static func prepare(_ track: Track) async throws -> URL {
        if case .station = BroadcastReference(track.url) { return try request(track).url }
        return try await IPTVStore.shared.prepare(track.url).url
    }
}
