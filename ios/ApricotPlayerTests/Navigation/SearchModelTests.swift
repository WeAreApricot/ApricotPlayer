import Foundation
import Testing
@testable import ApricotPlayer

@MainActor
struct SearchModelTests {
    private func track(_ title: String) -> Track { Track(title: title, url: URL(string: "https://example.com/\(title.count)")!, id: title) }

    private func hit(_ name: String) -> SearchHit { .vault(VaultTitle(number: name, name: name, category: .movies)) }

    private func model(_ tracks: [Track] = [], online: OnlineSearch, announce: @escaping @MainActor (String) -> Void = { _ in }) -> SearchModel {
        SearchModel(corpus: { SearchCorpus(tracks: tracks) }, catalogs: { [] }, online: online, announce: announce)
    }

    private func wait(until isDone: () -> Bool) async throws {
        while !isDone() { try await Task.sleep(for: .milliseconds(2)) }
    }

    @Test(.timeLimit(.minutes(1))) func lateAnswerOfAnOlderQueryIsIgnored() async throws {
        let gate = AsyncStream<Void>.makeStream()
        var finishedOld = false
        let model = model(online: OnlineSearch { section, text in
            if text == "staro" {
                // An old request that does not notice its cancellation.
                await Task { for await _ in gate.stream { break } }.value
                finishedOld = true
            }
            return [.vault(VaultTitle(number: text, name: text, category: .movies))]
        })
        model.scope = .audioVault
        model.submit("staro")
        try await Task.sleep(for: .milliseconds(20))
        model.submit("novo")
        try await wait { model.phases[.onlineVault] == .loaded }
        gate.continuation.yield()
        try await wait { finishedOld }
        try await Task.sleep(for: .milliseconds(20))
        #expect(model.hits[.onlineVault]?.map(\.id) == ["vault:novo"])
    }

    @Test(.timeLimit(.minutes(1))) func submittedSearchSpeaksOnceAndOneFailureLeavesOtherResults() async throws {
        var spoken: [String] = []
        let model = model([track("Jutro"), track("Jutranji pogovor"), track("Večer")], online: OnlineSearch { section, _ in
            if section == .onlineStations { throw RadioError.connection }
            return [SearchHit.vault(VaultTitle(number: "\(section)", name: "x", category: .movies))]
        }) { spoken.append($0) }
        model.type("jutr", delay: .zero)
        model.submit("jutr")
        // The search field reports the same text again.
        model.type("jutr")
        try await wait { !spoken.isEmpty }
        try await Task.sleep(for: .milliseconds(20))
        #expect(spoken == ["Najdeno pri tebi: 2, na spletu: 2. Nekateri viri niso odgovorili."])
        #expect(model.hits[.onlinePodcasts]?.count == 1)
        if case .failed = model.phases[.onlineStations] { } else { Issue.record("The failure must be shown in its section") }
    }

    @Test(.timeLimit(.minutes(1))) func addressIsNeverSentOnline() async throws {
        var requests = 0
        var spoken = 0
        let model = model(online: OnlineSearch { _, _ in requests += 1; return [] }) { _ in spoken += 1 }
        model.submit("https://ana:skrito@example.com")
        try await wait { spoken == 1 }
        #expect(requests == 0)
    }

    @Test func everyWordMustMatchWithoutAccents() async throws {
        let corpus = SearchCorpus(tracks: [track("Gozd poleti"), track("Čebele v gozdu"), track("Čebele")])
        let hits = try await corpus.search("gozd cebele", sections: [.tracks], catalogs: [])
        #expect(hits[.tracks]?.map(\.id) == ["track:Čebele v gozdu"])
    }

    @Test func renamedPlaylistKeepsItsRowAndDeletedOneLeaves() async throws {
        let file = URL.temporaryDirectory.appending(path: "SearchModelTests-\(UUID().uuidString)/library.json")
        defer { try? FileManager.default.removeItem(at: file.deletingLastPathComponent()) }
        let library = Library(file: file)
        library.playlists = [Playlist(name: "Jutro", tracks: []), Playlist(name: "Jutranja hoja", tracks: [])]
        let model = SearchModel(corpus: { SearchCorpus(playlists: library.playlists.map { ($0.id, $0.name) }) }, catalogs: { [] },
                                online: OnlineSearch { _, _ in [] }, announce: { _ in })
        model.type("jutr", delay: .zero)
        try await wait { model.query == "jutr" }
        let results = SearchResults(model: model, library: library, downloads: .shared)
        let ids = results.hits(in: .playlists).map(\.id)
        #expect(ids.count == 2)
        library.playlists[0].name = "Večer"
        #expect(results.hits(in: .playlists).map(\.id) == ids)
        library.playlists.remove(at: 0)
        #expect(results.hits(in: .playlists).map(\.id) == [ids[1]])
    }

    @Test func recentSearchesLeaveOutAddresses() throws {
        let name = "SearchModelTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let recent = RecentSearches(defaults: defaults)
        for text in ["jazz", "https://ana:skrito@example.com", "Jazz"] { recent.add(text) }
        #expect(RecentSearches(defaults: defaults).items == ["Jazz"])
    }
}
