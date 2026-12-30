/// What the podcasts on the phone told about their episodes. It outlives them: a podcast that is
/// gone is no list of deletions, and it does not make its private episodes public.
struct EpisodeMemory: Codable, Equatable, Sendable {
    /// Addresses of episodes with a saved position, by episode ID.
    var addresses: [String: String] = [:]
    /// Podcasts with a login.
    var loginFeeds: Set<String> = []
}
