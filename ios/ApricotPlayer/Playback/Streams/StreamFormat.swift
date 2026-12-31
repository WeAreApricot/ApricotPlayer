import Foundation

/// What a server really sends, read from the first bytes. Servers often name
/// the type wrongly, so the type decides only when the bytes do not.
enum StreamFormat: Equatable, Sendable {
    case hls, playlist, webPage, other
    case mpegTS, flash, matroska, ogg, windowsMedia, dash, avi

    init(contentType: String, head: Data) {
        let bytes = [UInt8](head.prefix(400))
        let text = String(decoding: head, as: UTF8.self).trimmed.lowercased()
        let type = contentType.lowercased()
        if text.hasPrefix("#extm3u") || text.hasPrefix("\u{FEFF}#extm3u") {
            self = text.contains("#ext-x-") ? .hls : .playlist
        } else if text.hasPrefix("[playlist]") {
            self = .playlist
        } else if text.hasPrefix("<!doctype html") || text.hasPrefix("<html") {
            self = .webPage
        } else if text.contains("<mpd") {
            self = .dash
        } else if bytes.starts(with: Array("FLV".utf8)) {
            self = .flash
        } else if bytes.starts(with: [0x1A, 0x45, 0xDF, 0xA3]) {
            self = .matroska
        } else if bytes.starts(with: Array("OggS".utf8)) {
            self = .ogg
        } else if bytes.starts(with: [0x30, 0x26, 0xB2, 0x75]) {
            self = .windowsMedia
        } else if bytes.starts(with: Array("RIFF".utf8)), bytes.dropFirst(8).starts(with: Array("AVI ".utf8)) {
            self = .avi
        } else if bytes.first == 0x47, bytes.count > 188 ? bytes[188] == 0x47 : type.hasPrefix("video/mp2t") {
            self = .mpegTS
        } else if type.hasPrefix("video/mp2t") {
            self = .mpegTS
        } else if type.hasPrefix("text/html") {
            self = .webPage
        } else {
            self = .other
        }
    }

    /// The name of a format the system player does not open.
    var unsupportedName: String? {
        switch self {
        case .mpegTS: "MPEG-TS"
        case .flash: "Flash Video"
        case .matroska: "Matroska"
        case .ogg: "Ogg"
        case .windowsMedia: "Windows Media"
        case .dash: "MPEG-DASH"
        case .avi: "AVI"
        case .hls, .playlist, .webPage, .other: nil
        }
    }
}
