import Foundation

enum DownloadFocus: Hashable {
    case row(UUID)
    case empty
    case select
    case storage

    /// Where VoiceOver continues after a row disappears: next row, previous row, then the empty state.
    static func afterRemoving(_ removed: Set<UUID>, from ids: [UUID]) -> DownloadFocus {
        guard let position = ids.firstIndex(where: removed.contains) else { return ids.first.map(row) ?? .empty }
        let next = ids[position...].first { removed.contains($0) == false }
        let previous = ids[..<position].last { removed.contains($0) == false }
        return (next ?? previous).map(row) ?? .empty
    }
}
