/// What Spotify should play.
enum SpotifyRequest: Hashable, Sendable {
    /// An album, a playlist or an artist, from the given item on.
    case context(String, from: String?)
    /// These, one after another.
    case items([String])

    /// More than enough for one sitting, and the request stays small.
    private static let limit = 100

    /// - Parameter index: the row that was chosen.
    init?(_ items: [SpotifyItem], at index: Int, in source: SpotifySource) {
        guard items.indices.contains(index), items[index].isPlayable else { return nil }
        switch source {
        case .inside(let parent) where parent.kind == .album || parent.kind == .playlist:
            self = .context(parent.uri, from: items[index].uri)
        case .search:
            self = .items([items[index].uri])
        default:
            self = .items(items[index...].filter(\.isPlayable).prefix(Self.limit).map(\.uri))
        }
    }
}
