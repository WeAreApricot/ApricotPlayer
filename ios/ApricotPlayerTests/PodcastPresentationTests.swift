import Foundation
import Testing
@testable import ApricotPlayer

struct PodcastPresentationTests {
    @Test(arguments: [
        (["a", "b", "c"], "b"), (["a", "c"], "c"), (["a"], "a"), (["x"], "x"),
    ])
    func focusReturnsToTheRowOrItsNearestSurvivor(_ current: [String], _ expected: String) {
        #expect(PodcastFocusReturn(origin: "b", order: ["a", "b", "c"]).target(in: current) == expected)
    }

    @Test func emptyListHasNoFocusTarget() {
        #expect(PodcastFocusReturn(origin: "b", order: ["b"]).target(in: []) == nil)
    }

    @Test func uncategorizedSubscriptionsComeLast() {
        let feeds = [("a", ""), ("b", "Šport"), ("c", "Novice")].map {
            PodcastFeed(url: URL(string: "https://example.com/\($0.0)")!, title: $0.0, category: $0.1)
        }
        #expect(PodcastFeedGroup.groups(feeds).map(\.category) == ["Novice", "Šport", ""])
        #expect(PodcastFeedGroup.groups(feeds, category: "Šport").flatMap(\.feeds).map(\.title) == ["b"])
    }

    @Test(arguments: [(0, "0 epizod"), (1, "1 epizoda"), (2, "2 epizodi"), (4, "4 epizode"), (5, "5 epizod"),
                      (11, "11 epizod"), (101, "101 epizoda"), (102, "102 epizodi")])
    func slovenianPlurals(_ count: Int, _ expected: String) {
        #expect(PodcastText.episodes(count) == expected)
    }

    @Test func filterCombinesStateAndQuery() {
        let episodes = [PodcastEpisode(id: "1", title: "Čebele", isPlayed: true), PodcastEpisode(id: "2", title: "Čebele znova"),
                        PodcastEpisode(id: "3", title: "Gozd")]
        #expect(PodcastEpisodeFilter.unplayed.apply(to: episodes, downloaded: [], query: "cebele").map(\.id) == ["2"])
        #expect(PodcastEpisodeFilter.inProgress.apply(to: episodes, downloaded: [], started: ["1", "3"], query: "").map(\.id) == ["3"])
        // A row that stops matching stays until the filter changes.
        #expect(PodcastEpisodeFilter.unplayed.apply(to: episodes, downloaded: [], query: "", kept: ["1"]).map(\.id) == ["1", "2", "3"])
        #expect(PodcastEpisodeFilter.downloaded.apply(to: episodes, downloaded: ["3"], query: "").map(\.id) == ["3"])
    }
}
