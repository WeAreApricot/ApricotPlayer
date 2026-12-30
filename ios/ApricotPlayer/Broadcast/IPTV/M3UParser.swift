import Foundation

/// Reads a channel list. Rows keep their order and repeats.
enum M3UParser {
    static let maximumSize = 24 * 1024 * 1024
    private static let maximumCount = 150_000
    private static let schemes: Set<String> = ["http", "https", "rtsp", "rtmp", "mms"]

    static func parse(_ data: Data, base: URL?) throws -> [IPTVChannel] {
        guard data.count <= maximumSize else { throw IPTVError.playlistTooLarge }
        var channels: [IPTVChannel] = []
        var seen: [String: Int] = [:]
        var info = ""
        var group = ""
        var agent: String?
        for part in decode(data).utf8.split(whereSeparator: { $0 == 10 || $0 == 13 }) {
            let line = String(Substring(part)).trimmed
            if line.isEmpty { continue }
            if line.hasPrefix("#") {
                if line.hasPrefix("#EXTINF:") {
                    info = String(line.dropFirst(8))
                } else if line.hasPrefix("#EXTGRP:") {
                    group = String(line.dropFirst(8)).trimmed
                } else if line.lowercased().hasPrefix("#extvlcopt:http-user-agent=") {
                    agent = String(line.dropFirst(27)).trimmed
                } else if line.hasPrefix("#EXT-X-TARGETDURATION") || line.hasPrefix("#EXT-X-STREAM-INF") {
                    throw IPTVError.hlsStream
                }
                continue
            }
            guard var link = PlaylistLink(line, relativeTo: base), isPlayable(link.url) else { continue }
            let (attributes, title) = fields(info)
            link.userAgent = link.userAgent ?? agent ?? attributes["user-agent"]
            let guideID = attributes["tvg-id"] ?? ""
            let name = IPTVChannel.shown(title.isEmpty ? attributes["tvg-name"] ?? "" : title)
            // The guide id or the name lasts when a channel is added above;
            // the row does not. Repeats are numbered.
            let lasting = guideID.isEmpty ? "name:\(name)" : "tvg:\(guideID)"
            seen[lasting, default: 0] += 1
            let count = seen[lasting, default: 1]
            channels.append(
                IPTVChannel(
                    id: count == 1 ? lasting : "\(lasting)#\(count)", name: name, group: attributes["group-title"] ?? group,
                    number: attributes["tvg-chno"] ?? "", guideID: guideID, link: link.text))
            guard channels.count <= maximumCount else { throw IPTVError.playlistTooLarge }
            info = ""
            group = ""
            agent = nil
        }
        guard !channels.isEmpty else { throw IPTVError.noChannels }
        return channels
    }

    private static func isPlayable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased() else { return false }
        return schemes.contains(scheme) && url.host()?.isEmpty == false
    }

    static func decode(_ data: Data) -> String {
        let text: String? = if data.starts(with: [0xFF, 0xFE]) || data.starts(with: [0xFE, 0xFF]) {
            String(data: data, encoding: .utf16)
        } else {
            String(data: data, encoding: .utf8) ?? String(data: data, encoding: .windowsCP1252) ?? String(data: data, encoding: .isoLatin1)
        }
        guard let text else { return "" }
        return text.hasPrefix("\u{FEFF}") ? String(text.dropFirst()) : text
    }

    /// The attributes and the title of an `#EXTINF` line. A comma ends the
    /// attributes only outside quotes.
    static func fields(_ info: String) -> (attributes: [String: String], title: String) {
        let bytes = Array(info.utf8)
        var attributes: [String: String] = [:]
        var index = 0
        var keyStart = 0
        while index < bytes.count {
            switch bytes[index] {
            case UInt8(ascii: ","):
                return (attributes, String(decoding: bytes[(index + 1)...], as: UTF8.self).trimmed)
            case UInt8(ascii: " "), UInt8(ascii: "\t"):
                index += 1
                keyStart = index
            case UInt8(ascii: "="):
                let key = String(decoding: bytes[keyStart..<index], as: UTF8.self).lowercased()
                index += 1
                let quote = index < bytes.count && (bytes[index] == UInt8(ascii: "\"") || bytes[index] == UInt8(ascii: "'")) ? bytes[index] : nil
                if quote != nil { index += 1 }
                let valueStart = index
                while index < bytes.count, quote.map({ bytes[index] != $0 }) ?? ![UInt8(ascii: " "), UInt8(ascii: ",")].contains(bytes[index]) {
                    index += 1
                }
                if !key.isEmpty { attributes[key] = String(decoding: bytes[valueStart..<index], as: UTF8.self).trimmed }
                if quote != nil, index < bytes.count { index += 1 }
                keyStart = index
            default:
                index += 1
            }
        }
        return (attributes, "")
    }
}
