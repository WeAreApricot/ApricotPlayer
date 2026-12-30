import Foundation

/// One result. Things the user can rename or delete are kept by identifier and read from their store when shown,
/// so a renamed one keeps its row and a deleted one leaves the list.
enum SearchHit: Identifiable, Sendable {
    case track(Track)
    case playlist(UUID)
    case bookmark(UUID)
    case feed(String)
    case episode(String)
    case station(Station)
    case channel(IPTVChannel, IPTVSource)
    case podcast(DirectoryPodcast)
    case vault(VaultTitle)

    /// Unique in the whole list; the same recording can be a file and an episode.
    var id: String {
        switch self {
        case .track(let track): "track:\(track.id)"
        case .playlist(let id): "playlist:\(id)"
        case .bookmark(let id): "bookmark:\(id)"
        case .feed(let id): "feed:\(id)"
        case .episode(let id): "episode:\(id)"
        case .station(let station): "station:\(station.id)"
        case .channel(let channel, let source): "channel:\(source.id):\(channel.id)"
        case .podcast(let podcast): "podcast:\(podcast.id)"
        case .vault(let title): "vault:\(title.id)"
        }
    }

    /// The same station can also be found online.
    func rowID(in section: SearchSection) -> String { "\(section):\(id)" }
}
