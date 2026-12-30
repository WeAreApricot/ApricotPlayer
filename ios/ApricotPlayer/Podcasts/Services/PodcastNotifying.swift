import Foundation

protocol PodcastNotifying: Sendable {
    func requestPermission() async -> Bool
    func isAllowed() async -> Bool
    func notify(feedID: String, feedTitle: String, episodes: [PodcastEpisode]) async
}
