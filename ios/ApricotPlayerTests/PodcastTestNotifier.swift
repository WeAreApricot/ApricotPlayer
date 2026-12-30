import Foundation
@testable import ApricotPlayer

actor PodcastTestNotifier: PodcastNotifying {
    private let allows: Bool
    private(set) var delivered: [[String]] = []

    init(allows: Bool = true) { self.allows = allows }

    func requestPermission() async -> Bool { allows }
    func isAllowed() async -> Bool { allows }
    func notify(feedID: String, feedTitle: String, episodes: [PodcastEpisode]) async {
        delivered.append(episodes.map(\.title))
    }
}
