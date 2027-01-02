import Foundation

enum SearchRoute: Hashable {
    case all(SearchSection)
    case playlist(UUID)
    case feed(String)
    case episode(PodcastEpisodeContext)
    case podcast(DirectoryPodcast)
    case station(String)
    case channel(ChannelDestination, IPTVSource)
    case vault(VaultTitle)
    case transcripts(String)
    case youtube(String)
    case spotify(String)
}
