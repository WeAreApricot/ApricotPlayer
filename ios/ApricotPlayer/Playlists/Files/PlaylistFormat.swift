import Foundation
import UniformTypeIdentifiers

/// The formats the desktop player writes.
enum PlaylistFormat: String, CaseIterable, Identifiable, Sendable {
    case m3u8, m3u, json

    var id: Self { self }
    var fileExtension: String { rawValue }

    var title: String {
        switch self {
        case .m3u8: "M3U8"
        case .m3u: "M3U"
        case .json: String(localized: "JSON za ApricotPlayer")
        }
    }

    var contentType: UTType {
        self == .json ? .json : .m3uPlaylist
    }

    /// The types that can be imported.
    static let importTypes: [UTType] = [.m3uPlaylist, .json]
        + ["m3u8", "pls", "xspf", "asx", "cue"].compactMap { UTType(filenameExtension: $0) }
}
