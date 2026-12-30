import Foundation

/// A media item as the desktop player writes it; only the parts a phone uses.
struct DesktopPlaylistItem: Codable {
    var id: String
    var source: String
    var kind: String
    var title: String
    var url: String?
    var localPath: String?
    var channel: String?
    var duration: Double?
    var metadata: DesktopPlaylistMetadata?

    enum CodingKeys: String, CodingKey {
        case id, source, kind, title, url, channel, metadata
        case localPath = "local_path"
        case duration = "duration_seconds"
    }

    /// `nil` for a track that must not leave the device or has no address elsewhere.
    init?(_ track: Track) {
        guard let location = PlaylistLocation.shared(track) else { return nil }
        id = SyncAddress.isShareable(name: track.id) ? track.id : location
        title = track.title
        channel = SyncAddress.isShareable(name: track.subtitle) ? track.subtitle : nil
        duration = track.duration.flatMap { $0.isFinite && $0 >= 0 ? $0 : nil }
        metadata = DesktopPlaylistMetadata(thumbnail: track.artwork.flatMap { SyncAddress.portable($0.absoluteString) })
        if track.url.isFileURL { localPath = location } else { url = location }
        switch track.kind {
        case .file: (source, kind) = ("local", "audio")
        case .direct: (source, kind) = ("direct", "unknown")
        case .episode: (source, kind) = ("podcast", "podcast_episode")
        case .audioVault: (source, kind) = ("audiovault", "unknown")
        case .radio:
            (source, kind) = ("direct", "live_stream")
            let station = track.id.hasPrefix("radio:") ? String(track.id.dropFirst("radio:".count)) : track.id
            if !station.contains("://"), !station.contains("?"), !station.contains("#") {
                metadata?.radioStation = station
            }
        case .iptv: return nil
        }
    }

    var entry: PlaylistFileEntry {
        let isPrivate = metadata?.isPrivate == true || metadata?.iptvChannel != nil
        let isPlayable = ["direct", "local", "podcast", "audiovault"].contains(source) && !isPrivate && metadata?.isFolder != true
        let station = metadata?.radioStation
        let kind: Track.Kind? = switch source {
        case "podcast": .episode
        case "audiovault": .audioVault
        default: station != nil || self.kind == "live_stream" ? .radio : nil
        }
        return PlaylistFileEntry(
            // An empty address is reported as an entry that cannot be added.
            location: isPlayable ? localPath ?? url ?? "" : "",
            title: title, subtitle: channel ?? "", duration: duration, kind: kind,
            id: station.map { "radio:\($0)" } ?? id,
            artwork: metadata?.thumbnail.flatMap(URL.init(string:)).flatMap { $0.scheme?.lowercased() == "https" ? $0 : nil }
        )
    }
}
