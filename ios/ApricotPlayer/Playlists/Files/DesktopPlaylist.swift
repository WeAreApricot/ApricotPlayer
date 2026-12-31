import Foundation

/// The JSON playlist of the desktop player, version 1.
struct DesktopPlaylist: Codable {
    var version: Int?
    var title: String?
    var description: String?
    var items: [DesktopPlaylistItem]

    static func read(_ data: Data) throws -> PlaylistFile {
        guard let value = try? JSONDecoder().decode(DesktopPlaylist.self, from: data) else {
            throw PlaylistFileError.unreadable
        }
        guard value.version ?? 1 == 1 else { throw PlaylistFileError.unknownFormat }
        return PlaylistFile(title: value.title ?? "", entries: value.items.map(\.entry))
    }
}
