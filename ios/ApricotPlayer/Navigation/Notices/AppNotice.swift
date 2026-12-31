import Foundation

/// One entry of Obvestila. It names its recording only by identifier, never by address.
struct AppNotice: Identifiable, Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable { case episode, downloadFinished, downloadFailed }

    /// The same episode or download replaces its older notice.
    let id: String
    var kind: Kind
    var trackID: String
    var title: String
    var source: String
    /// Why a download failed.
    var detail = ""
    var date = Date.now
    var isRead = false

    static func episodeID(_ id: String) -> String { "episode:\(id)" }
    static func downloadID(_ id: String) -> String { "download:\(id)" }

    var target: NoticeTarget {
        kind == .episode || PodcastEpisode.feedID(of: trackID) != nil ? .episode(trackID) : .downloads
    }

    var kindName: LocalizedStringResource {
        switch kind {
        case .episode: "Nova epizoda"
        case .downloadFinished: "Preneseno"
        case .downloadFailed: "Prenos ni uspel"
        }
    }

    var symbol: String {
        switch kind {
        case .episode: "sparkles"
        case .downloadFinished: "arrow.down.circle"
        case .downloadFailed: "exclamationmark.triangle"
        }
    }
}

extension AppNotice {
    init(episode: PodcastEpisode, feedTitle: String) {
        self.init(id: Self.episodeID(episode.id), kind: .episode, trackID: episode.id, title: episode.title, source: feedTitle)
    }

    init?(_ record: DownloadRecord) {
        let track = record.track
        // A bare link shows its address as a title, and such an address can be private.
        let title = track.title.contains("://") ? String(localized: "Posnetek s povezave") : track.title
        let source = track.subtitle.contains("://") ? "" : track.subtitle
        switch record.state {
        case .completed:
            self.init(id: Self.downloadID(record.id.uuidString), kind: .downloadFinished, trackID: track.id, title: title, source: source)
        case .failed(let failure):
            self.init(id: Self.downloadID(record.id.uuidString), kind: .downloadFailed, trackID: track.id, title: title, source: source,
                      detail: String(localized: failure.explanation))
        default: return nil
        }
        // An address is the identifier of a direct link, so only the download is named.
        if track.kind != .episode { trackID = record.id.uuidString }
    }
}
