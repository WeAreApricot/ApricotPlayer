import UserNotifications

struct PodcastNotifier: PodcastNotifying {
    static let feedKey = "podcastFeedID"
    static let episodeKey = "podcastEpisodeID"
    private static let maximumSeparate = 5

    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func isAllowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    func notify(feedID: String, feedTitle: String, episodes: [PodcastEpisode]) async {
        guard await isAllowed() else { return }
        // One notification for each episode, so a tap opens exactly that one. A long list opens the podcast.
        guard episodes.count <= Self.maximumSeparate else {
            await post(id: "feed:\(feedID)", title: feedTitle, body: PodcastText.newEpisodes(episodes.count),
                       feedID: feedID, info: [Self.feedKey: feedID])
            return
        }
        for (index, episode) in episodes.enumerated() {
            await post(id: AppNotice.episodeID(episode.id), title: feedTitle, body: episode.title, feedID: feedID,
                       info: [Self.feedKey: feedID, Self.episodeKey: episode.id], hasSound: index == 0)
        }
    }

    private func post(id: String, title: String, body: String, feedID: String, info: [String: String], hasSound: Bool = true) async {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        if hasSound { content.sound = .default }
        content.threadIdentifier = feedID
        content.userInfo = info
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: id, content: content, trigger: nil))
    }
}
