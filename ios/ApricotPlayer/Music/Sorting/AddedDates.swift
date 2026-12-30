import Foundation

/// When recordings came to this device: their download, otherwise their file. Streams have no date.
@MainActor
enum AddedDates {
    static func read(_ tracks: [Track], library: Library, downloads: Downloads) -> [Track.ID: Date] {
        var dates = Dictionary(downloads.completed.compactMap { record in
            record.completedAt.map { (record.track.id, $0) }
        }, uniquingKeysWith: max)
        for track in tracks where dates[track.id] == nil {
            let url = library.resolvedURL(for: track)
            guard url.isFileURL, let values = try? url.resourceValues(forKeys: [.addedToDirectoryDateKey, .creationDateKey]) else { continue }
            dates[track.id] = values.addedToDirectoryDate ?? values.creationDate
        }
        return dates
    }
}
