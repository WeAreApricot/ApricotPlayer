import Foundation

/// The searches that use the network. They start only when the user asks for them.
struct OnlineSearch {
    var run: @MainActor (SearchSection, String) async throws -> [SearchHit]

    static let live = OnlineSearch { section, text in
        switch section {
        case .onlinePodcasts:
            do {
                return try await PodcastStore.shared.service
                    .search(text, country: Locale.current.region?.identifier ?? "SI").map(SearchHit.podcast)
            } catch {
                throw PodcastError(error)
            }
        case .onlineStations:
            let store = RadioStore.shared
            return try await store.client.stations(.all, search: text, global: store.library.globalFilters)
                .stations.map(SearchHit.station)
        case .onlineVault:
            // A client of its own does not disturb a running download.
            let client = VaultClient()
            do {
                async let movies = client.search(text, in: .movies)
                async let shows = client.search(text, in: .shows)
                return try await (movies.titles + shows.titles).map(SearchHit.vault)
            } catch {
                throw VaultError.from(error)
            }
        default: return []
        }
    }
}
