import Foundation
import Testing
@testable import ApricotPlayer

struct PlaylistCollectionTests {
    @Test func namesAreTrimmedAndUnique() throws {
        var playlists: [Playlist] = []
        let morning = try playlists.create(named: "  Za  jutro ")
        #expect(morning.name == "Za jutro")
        #expect(throws: PlaylistNameError.taken) { try playlists.create(named: "ZA JUTRO") }
        #expect(throws: PlaylistNameError.empty) { try playlists.create(named: " \n") }
        // Changing only the case of its own name is allowed.
        try playlists.rename(morning.id, to: "Za Jutro")
        #expect(playlists.map(\.name) == ["Za Jutro"])
        #expect(playlists.freeName("za jutro") == "za jutro 2")
        #expect(playlists.freeName("  ") == "Seznam")
    }

    @Test func aCopyHasItsOwnIdentityAndStandsBelow() throws {
        var playlists = [Playlist(name: "A", tracks: [.sample("x"), .sample("x")]), Playlist(name: "B")]
        let duplicate = playlists.duplicate(playlists[0].id)
        let copy = try #require(duplicate)
        #expect(playlists.map(\.name) == ["A", "A 2", "B"])
        #expect(copy.id != playlists[0].id)
        #expect(copy.tracks.count == 2)
    }

    @Test func aTrackMayBeAddedTwice() {
        var playlists = [Playlist(name: "A", tracks: [.sample("x")])]
        playlists.append([.sample("x")], to: playlists[0].id)
        #expect(playlists[0].tracks.count == 2)
    }

    @Test(arguments: zip(
        [0, 1, 2, 3, 4, 5, 11, 101, 102],
        ["0 posnetkov", "1 posnetek", "2 posnetka", "3 posnetki", "4 posnetki", "5 posnetkov", "11 posnetkov", "101 posnetek", "102 posnetka"]
    ))
    func countsUseTheRightNumberForm(count: Int, text: String) {
        #expect(PlaylistText.tracks(count) == text)
    }
}
