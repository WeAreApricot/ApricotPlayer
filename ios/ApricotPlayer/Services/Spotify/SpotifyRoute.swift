enum SpotifyRoute: Hashable {
    case list(SpotifySource)
    case player
    case add(SpotifyItem)
}
