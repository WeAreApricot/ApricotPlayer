import Foundation

/// Saved copies of one podcast, or all other recordings together.
struct DownloadGroup: Identifiable, Equatable {
    static let other = "other"

    let id: String
    let title: String
    var records: [DownloadRecord]

    var byteCount: Int64 { records.reduce(0) { $0 + ($1.byteCount ?? 0) } }

    /// The largest group comes first.
    static func groups(_ records: [DownloadRecord]) -> [DownloadGroup] {
        var order: [String] = []
        var groups: [String: DownloadGroup] = [:]
        for record in records {
            let track = record.track
            let isEpisode = track.kind == .episode && !track.subtitle.isEmpty
            let id = isEpisode ? PodcastEpisode.feedID(of: track.id) ?? track.subtitle : other
            if groups[id] == nil {
                order.append(id)
                groups[id] = DownloadGroup(id: id, title: isEpisode ? track.subtitle : String(localized: "Drugi posnetki"), records: [])
            }
            groups[id]?.records.append(record)
        }
        return order.compactMap { groups[$0] }.sorted { $0.byteCount > $1.byteCount }
    }
}
