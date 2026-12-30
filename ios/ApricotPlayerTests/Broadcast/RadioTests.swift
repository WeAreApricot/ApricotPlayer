import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
struct RadioTests {
    private let folder: TemporaryFolder
    private let secrets = MemorySecretStore()

    init() throws {
        folder = try TemporaryFolder()
    }

    private func store(_ server: FakeServer) -> RadioStore {
        RadioStore(directory: folder.url, secrets: secrets, client: RadioClient(http: server.http))
    }

    nonisolated private static func json(_ id: Int, name: String = "Postaja", country: String = "SI", works: Int = 1) -> String {
        "{\"stationuuid\":\"00000000-0000-0000-0000-00000000000\(id)\",\"name\":\"\\t\(name)\",\"url\":\"https://radio.test/\(id)\",\"countrycode\":\"\(country)\",\"codec\":\"MP3\",\"bitrate\":\(id * 64),\"lastcheckok\":\(works),\"tags\":\"rock,pop\",\"language\":null}"
    }

    @Test func stationsWithOneNameSayTheirQuality() throws {
        let stations = try JSONDecoder().decode([Station].self, from: Data("[\(Self.json(1)),\(Self.json(2)),\(Self.json(3, name: "Druga"))]".utf8))
        let rows = Station.rows(stations)
        #expect(rows.map(\.track.title) == ["Postaja", "Postaja", "Druga"])
        #expect(rows.map(\.track.subtitle) == ["MP3 64 kbps", "MP3 128 kbps", ""])
        #expect(rows[0].track.kind == .radio)
        #expect(Set(rows.map(\.track.id)).count == 3)
    }

    @Test func filtersAreSentAndCheckedAgain() async throws {
        let server = FakeServer { _ in "[\(Self.json(1)),\(Self.json(2, country: "DE")),\(Self.json(3, works: 0))]" }
        let page = try await RadioClient(http: server.http).stations(
            .tag("rock"), search: "a+b", global: .initialForAllLists, local: RadioFilters(country: "si", tags: "pop"))
        #expect(page.stations.map(\.bitrate) == [64])
        #expect(page.received == 3)
        let request = try #require(server.sent.first)
        #expect(request.value(of: "tagList") == "rock,pop")
        #expect(request.value(of: "hidebroken") == "true")
        #expect(request.value(of: "countrycode") == "si")
        #expect(request.url?.absoluteString.contains("a%2Bb") == true)
    }

    /// The catalog ignores a filter in the query and answers with every tag.
    @Test func directoriesAreSearchedInThePath() async throws {
        let server = FakeServer { _ in "[]" }
        _ = try await RadioClient(http: server.http).directory(.tags, search: " r&b/soul ")
        #expect(server.sent.first?.url?.path(percentEncoded: true) == "/json/tags/r&b%2Fsoul")
    }

    @Test func readingTriesAnotherServerButAVoteDoesNot() async throws {
        let server = FakeServer { _ in throw HTTPFailure.status(502) }
        let client = RadioClient(http: server.http)
        await #expect(throws: RadioError.http(502)) { try await client.directory(.tags) }
        #expect(Set(server.sent.compactMap { $0.url?.host() }).count == 2)
        await #expect(throws: RadioError.http(502)) { try await client.vote("00000000-0000-0000-0000-000000000001") }
        #expect(server.sent.count == 3)
        await #expect(throws: RadioError.invalidStation) { try await client.vote("../x") }
        #expect(server.sent.count == 3)
    }

    @Test func aFailedReloadKeepsTheStations() async throws {
        let isDown = Flag()
        let store = store(FakeServer { _ in
            if isDown.value { throw HTTPFailure.connection }
            return "[\(Self.json(1))]"
        })
        let model = StationListModel(list: .category(.all), store: store)
        await model.loadIfNeeded()
        #expect(model.phase == .loaded)
        isDown.value = true
        await model.reload()
        #expect(model.rows.count == 1)
        #expect(model.phase == .failed(RadioError.connection.localizedDescription))
    }

    @Test func favoritesHistoryAndFiltersSurviveARestart() throws {
        let server = FakeServer { _ in "{}" }
        let first = store(server)
        let station = try JSONDecoder().decode(Station.self, from: Data(Self.json(1).utf8))
        #expect(try first.toggleFavorite(station))
        first.played(station)
        first.played(station)
        try first.setFilters(global: RadioFilters(minimumBitrate: 64, onlyWorking: true), local: RadioFilters(codec: "AAC+"), for: .category(.trending))
        let second = store(server)
        #expect(second.library == first.library)
        #expect(second.library.recent.count == 1)
        #expect(second.filters(for: .category(.trending)).codec == "AAC+")
        #expect(second.filters(for: .category(.all)) == RadioFilters())
        #expect(try !second.toggleFavorite(station))
    }

    @Test func aPrivateStationIsOnlyReferredTo() async throws {
        let store = store(FakeServer { _ in "" })
        try await store.saveStation(name: "Moja", address: "https://radio.test/stream?token=FAKE_SECRET", replacing: nil)
        let station = try #require(store.library.myStations.first)
        try store.toggleFavorite(station)
        let track = try #require(station.track())
        #expect(BroadcastReference(track.url) == .station(station.id))
        // Library opens references and leaves history out by this kind.
        #expect(track.kind == .iptv)
        #expect(store.privateStream(id: station.id)?.query() == "token=FAKE_SECRET")
        for saved in [try JSONEncoder().encode(track), try folder.contents()] {
            #expect(saved.range(of: Data("FAKE_SECRET".utf8)) == nil)
        }
        // Without a login the address is public again and nothing stays behind.
        try await store.saveStation(name: "Javna", address: "https://radio.test/stream", replacing: station)
        #expect(store.library.favorites.first?.name == "Javna")
        #expect(store.privateStream(id: station.id) == nil)
    }

    @Test func aStationPlaylistIsReadWhenSaved() async throws {
        let store = store(FakeServer { _ in "[playlist]\nFile1=https://radio.test/live\nTitle1=Moja\n" })
        try await store.saveStation(name: "Moja", address: "https://radio.test/a.pls", replacing: nil)
        let station = try #require(store.library.myStations.first)
        #expect(store.address(of: station)?.absoluteString == "https://radio.test/live")
        #expect(store.typedAddress(of: station) == "https://radio.test/a.pls")
        await #expect(throws: RadioError.badAddress) { try await store.saveStation(name: "x", address: "radio.test", replacing: nil) }
    }

    @Test func countriesAreFoundInTheUsersLanguage() async {
        let server = FakeServer { _ in "[{\"name\":\"Germany\",\"iso_3166_1\":\"DE\",\"stationcount\":5},{\"name\":\"Slovenia\",\"iso_3166_1\":\"SI\",\"stationcount\":2}]" }
        let model = RadioDirectoryModel(directory: .countries, client: RadioClient(http: server.http), locale: Locale(identifier: "sl_SI"))
        await model.load(search: "")
        #expect(model.entries.map(\.name) == ["Nemčija", "Slovenija"])
        await model.load(search: "nemcija")
        #expect(model.entries.map(\.countryCode) == ["DE"])
        await model.load(search: "slovenia")
        #expect(model.entries.map(\.countryCode) == ["SI"])
        #expect(server.sent.count == 1)
    }

    @Test func songTitles() {
        #expect(SongReader.title(in: Array("StreamTitle='Don't Stop - Čas';StreamUrl='';\0\0".utf8)) == "Don't Stop - Čas")
        #expect(SongReader.title(in: Array("StreamTitle='';\0".utf8)) == nil)
    }
}
