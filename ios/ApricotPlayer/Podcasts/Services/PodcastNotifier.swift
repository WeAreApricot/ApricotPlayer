import UserNotifications

struct PodcastNotifier: PodcastNotifying {
    static let feedKey = "podcastFeedID"
    static let episodeKey = "podcastEpisodeID"

    func requestPermission() async -> Bool {
        (try? await UNUserNotificationCenter.current().requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func isAllowed() async -> Bool {
        let status = await UNUserNotificationCenter.current().notificationSettings().authorizationStatus
        return status == .authorized || status == .provisional
    }

    func notify(feedID: String, feedTitle: String, episodes: [PodcastEpisode]) async {
        guard let newest = episodes.first, await isAllowed() else { return }
        let content = UNMutableNotificationContent()
        content.title = feedTitle
        content.body = episodes.count == 1
            ? newest.title
            : String(localized: "\(PodcastText.newEpisodes(episodes.count)). Najnovejša: \(newest.title)")
        content.sound = .default
        content.threadIdentifier = "podcasts"
        content.userInfo = [Self.feedKey: feedID, Self.episodeKey: newest.id]
        let request = UNNotificationRequest(identifier: newest.id, content: content, trigger: nil)
        try? await UNUserNotificationCenter.current().add(request)
    }
}
