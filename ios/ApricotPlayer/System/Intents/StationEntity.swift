import AppIntents

struct StationEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Radijska postaja"
    static let defaultQuery = StationQuery()

    let id: String
    let name: String

    var displayRepresentation: DisplayRepresentation { DisplayRepresentation(title: "\(name)") }
}

/// Own, favorite and recently played stations. Their addresses never leave the app.
struct StationQuery: EntityStringQuery {
    @MainActor
    static func stations() -> [Station] {
        let library = RadioStore.shared.library
        var known = Set<String>()
        return (library.favorites + library.myStations + library.recent).filter { known.insert($0.id).inserted }
    }

    @MainActor
    private func all() -> [StationEntity] { Self.stations().map { StationEntity(id: $0.id, name: $0.name) } }

    func entities(for identifiers: [String]) async throws -> [StationEntity] {
        await all().filter { identifiers.contains($0.id) }
    }

    func entities(matching text: String) async throws -> [StationEntity] {
        await all().filter { $0.name.localizedStandardContains(text) }
    }

    func suggestedEntities() async throws -> [StationEntity] { await all() }
}
