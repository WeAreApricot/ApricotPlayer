import SwiftUI

struct SearchRouteView: View {
    @Environment(Library.self) private var library
    let route: SearchRoute
    let results: SearchResults
    private let podcasts = PodcastStore.shared

    var body: some View {
        switch route {
        case .all(.onlineStations): StationListView(list: .search(results.model.onlineQuery))
        case .all(let section): SearchAllView(section: section, results: results)
        case .playlist(let id):
            if let playlist = library.playlists.first(where: { $0.id == id }) { PlaylistView(playlist: playlist) }
        case .feed(let id): PodcastFeedView(feedID: id, store: podcasts)
        case .episode(let context): PodcastEpisodeView(context: context, store: podcasts)
        case .podcast(let podcast): PodcastPreviewView(podcast: podcast, store: podcasts)
        case .station(let id):
            if let station = results.station(id) { StationDetailsView(station: station) }
        case .channel(.details(let channel), let source):
            ChannelDetailsView(channel: channel, session: IPTVStore.shared.session(for: source))
        case .channel(.episodes(let series), let source):
            EpisodesView(series: series, session: IPTVStore.shared.session(for: source))
        case .vault(let title):
            VaultTitleView(title: title, model: .shared).task { await VaultModel.shared.prepare() }
        case .transcripts(let text):
            TranscriptSearchView(query: text) { results.transcriptSources }
        case .youtube(let query): YouTubeListView(source: .search(query, nil))
        case .spotify(let query): SpotifyListView(source: .search(query, nil))
        }
    }
}
