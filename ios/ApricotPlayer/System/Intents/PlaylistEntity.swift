import AppIntents

struct PlaylistEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Seznam predvajanja"
    static let defaultQuery = PlaylistQuery()

    let id: UUID
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

struct PlaylistQuery: EntityStringQuery {
    @MainActor
    private func all() -> [PlaylistEntity] {
        AppSession.current?.library.playlists.map { PlaylistEntity(id: $0.id, name: $0.name) } ?? []
    }

    func entities(for identifiers: [UUID]) async throws -> [PlaylistEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching text: String) async throws -> [PlaylistEntity] {
        await all().filter { $0.name.localizedStandardContains(text) }
    }

    func suggestedEntities() async throws -> [PlaylistEntity] { await all() }
}
