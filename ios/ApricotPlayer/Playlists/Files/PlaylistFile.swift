import Foundation

struct PlaylistFile: Equatable, Sendable {
    var title = ""
    var entries: [PlaylistFileEntry] = []
}
