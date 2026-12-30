import Testing
@testable import ApricotPlayer

struct EpisodeSeasonTests {
    @Test func episodesSayTheirSeriesAndKeepTheirIdentity() {
        let source = IPTVSource(name: "Dom", kind: .xtream)
        let series = IPTVChannel(id: "series:1", name: "Serija", kind: .series, providerID: "1")
        let episodes = [("7", "1"), ("8", "1"), ("9", "2")].map {
            IPTVChannel(id: "episode:\($0.0)", name: "Naslov", group: $0.1, number: "3", kind: .episode, providerID: $0.0, fileExtension: "mp4")
        }
        let seasons = EpisodeSeason.seasons(episodes, of: series, in: source)
        #expect(seasons.map(\.id) == ["1", "2"])
        let tracks = seasons.flatMap(\.episodes).map(\.track)
        #expect(tracks.map(\.id) == episodes.map { $0.track(in: source).id })
        #expect(tracks.first?.title == "3. Naslov")
        #expect(tracks.first?.subtitle == "Serija")
    }
}
