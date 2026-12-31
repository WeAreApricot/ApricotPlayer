enum PodcastExchangeFormat: Sendable {
    /// Subscriptions for any podcast app.
    case opml
    /// Subscriptions with episodes and listening state for ApricotPlayer on a computer.
    case desktop

    var fileName: String {
        switch self {
        case .opml: "ApricotPlayer-podkasti.opml"
        case .desktop: "rss_feeds.json"
        }
    }
}
