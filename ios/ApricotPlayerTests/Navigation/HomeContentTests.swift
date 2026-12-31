import Foundation
import Testing
@testable import ApricotPlayer

struct HomeContentTests {
    @Test func savedOrderKeepsEverySectionOnceAfterAnUpdate() {
        let sections = HomeSection.ordered("recent,shortcuts,removed,shortcuts,resume")
        #expect(sections.prefix(3) == [.recent, .shortcuts, .resume])
        #expect(sections.count == Set(sections).count)
        #expect(Set(sections) == Set(HomeSection.allCases))
    }

    private func track(_ id: String, title: String? = nil) -> Track {
        Track(title: title ?? id, url: URL(string: "https://example.com/\(id).mp3")!, id: id)
    }

    @Test func recordingAppearsOnlyInItsMostUsefulSection() {
        let lists = HomeLists(resume: track("a"), new: [track("a"), track("b")], positions: ["a": 5, "c": 5, "d": 5],
                              all: [track("c")], later: [track("d")], history: [track("a"), track("c"), track("e")])
        #expect(lists.tracks.mapValues { $0.map(\.id) } == [
            .resume: ["a"], .new: ["b"], .unfinished: ["c"], .later: ["d"], .recent: ["e"],
        ])
    }

    @Test func sectionUnderVoiceOverKeepsItsRowsUntilFocusLeaves() {
        var content = HomeContent()
        content.update(to: HomeLists(later: [track("a"), track("b")]), holding: nil)
        let changed = HomeLists(later: [track("c"), track("a", title: "Novo ime")])
        content.update(to: changed, holding: .later)
        #expect(content.rows[.later]?.map(\.title) == ["Novo ime", "b"])
        content.update(to: changed, holding: nil)
        #expect(content.rows[.later]?.map(\.id) == ["c", "a"])
    }

    @Test func wholeListIsOfferedOnlyWhenThereIsMore() {
        var content = HomeContent()
        content.update(to: HomeLists(later: ["a", "b", "c"].map { track($0) }), holding: nil)
        #expect(!content.showsWhole(.later))
        content.update(to: HomeLists(later: ["a", "b", "c", "d"].map { track($0) }), holding: nil)
        #expect(content.rows[.later]?.count == 3)
        #expect(content.showsWhole(.later))
    }

    @MainActor @Test func finishedRecordingLeavesTheListOnlyWhenChosen() throws {
        let name = "HomeContentTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: name))
        let folder = URL.temporaryDirectory.appending(path: name)
        defer {
            defaults.removePersistentDomain(forName: name)
            try? FileManager.default.removeItem(at: folder)
        }
        let library = Library(file: folder.appending(path: "library.json"))
        library.later = [track("a"), track("b")]
        library.finishedListening(to: track("a"), defaults: defaults)
        #expect(library.later.count == 2)
        defaults.set(true, forKey: Library.removesFinishedKey)
        library.finishedListening(to: track("a"), defaults: defaults)
        #expect(library.later.map(\.id) == ["b"])
    }
}
