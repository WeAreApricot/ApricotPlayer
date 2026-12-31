import AppIntents

struct PodcastEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Podkast"
    static let defaultQuery = PodcastQuery()

    /// A digest. The identity of a feed is its address, and Shortcuts would sync it between devices.
    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }

    init(_ feed: PodcastFeed) {
        id = Self.id(of: feed)
        name = feed.title
    }

    static func id(of feed: PodcastFeed) -> String { BroadcastReference.digest(feed.id) }
}

struct PodcastQuery: EntityStringQuery {
    @MainActor
    private func all() async -> [PodcastEntity] {
        await PodcastStore.shared.load()
        return PodcastStore.shared.feeds.map(PodcastEntity.init)
    }

    func entities(for identifiers: [String]) async throws -> [PodcastEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching text: String) async throws -> [PodcastEntity] {
        await all().filter { $0.name.localizedStandardContains(text) }
    }

    func suggestedEntities() async throws -> [PodcastEntity] { await all() }
}
