import CryptoKit
import Foundation

/// One media row in the desktop's JSON files.
enum DesktopRow {
    /// Pages and feeds, which a player on the phone cannot open directly.
    private static let containers: Set<String> = [
        "playlist", "channel", "user", "rss_feed", "podcast_feed", "tv_show",
    ]

    /// Private and unsupported rows stay on the computer, whatever their address.
    static func staysThere(_ row: JSONValue) -> Bool {
        let kind = row["kind"]?.text?.lowercased() ?? ""
        let source = (row["source"]?.text ?? row["provider"]?.text ?? "").lowercased()
        return row["apricot_private_address"] == .bool(true)
            || row.fields?.keys.contains { $0.hasPrefix("iptv_") || $0.hasPrefix("stalker_") } == true
            || row["http_headers"] != nil
            || row["local_path"]?.text?.isEmpty == false
            || row["path"]?.text?.isEmpty == false
            || row["apricot_sync_file"] != nil
            || row["apricot_segment_start"] != nil
            || kind == "local_file" || containers.contains(kind)
            || ["audiovault", "iptv", "spotify", "youtube"].contains { kind.hasPrefix($0) }
            || ["audiovault", "spotify", "youtube", "soundcloud"].contains { source.contains($0) }
    }

    static func rawAddress(_ row: JSONValue) -> String? {
        [row["url"]?.text, row["webpage_url"]?.text].compactMap(\.self).first { !$0.isEmpty }
    }

    static func address(_ row: JSONValue, hiding blocked: Set<String>) -> String? {
        guard !staysThere(row), let raw = rawAddress(row), let address = SyncAddress.portable(raw),
              !blocked.contains(address) else { return nil }
        return address
    }

    static func track(_ row: JSONValue, at address: String) -> Track? {
        guard let url = URL(string: address) else { return nil }
        let kind = row["kind"]?.text?.lowercased() ?? ""
        let trackKind: Track.Kind = if kind.hasPrefix("rss") || kind == "podcast_episode" {
            .episode
        } else if kind.hasPrefix("live") || row["radio_station_id"] != nil {
            .radio
        } else {
            .direct
        }
        let title = row["title"]?.text ?? ""
        return Track(
            title: title.isEmpty ? url.lastPathComponent : title, url: url,
            subtitle: row["channel"]?.text ?? "", kind: trackKind,
            duration: row["duration_seconds"]?.seconds
        )
    }

    static func make(_ track: Track, at address: String) -> JSONValue {
        let kind = switch track.kind {
        case .episode: "rss_item"
        case .radio: "live_stream"
        default: "audio"
        }
        let title = shareable(track.title) ?? URL(string: address)?.lastPathComponent ?? address
        var row: [String: JSONValue] = [
            "title": .string(title), "channel": .string(shareable(track.subtitle) ?? ""),
            "kind": .string(kind), "url": .string(address), "webpage_url": .string(address),
        ]
        if let duration = track.duration, duration.isFinite, duration >= 0 {
            row["duration_seconds"] = .number(duration)
        }
        return .object(row)
    }

    private static func shareable(_ text: String) -> String? {
        text.isEmpty || text.hasPrefix("/") || !SyncAddress.isShareable(name: text) ? nil : text
    }

    /// Bookmark IDs of the desktop are text. The same text always gives the
    /// same UUID, so a bookmark is recognized again without extra fields.
    static func bookmarkKey(_ row: JSONValue, address: String) -> String {
        let id = row["id"]?.text ?? ""
        if let uuid = UUID(uuidString: id) { return uuid.uuidString }
        let source = id.isEmpty
            ? "\(address)|\(row["position"]?.seconds ?? 0)|\(row["name"]?.text ?? "")" : id
        let bytes = Array(SHA256.hash(data: Data(source.utf8)).prefix(16))
        return NSUUID(uuidBytes: bytes).uuidString
    }
}
