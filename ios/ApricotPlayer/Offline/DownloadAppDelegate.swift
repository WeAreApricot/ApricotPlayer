import UIKit
import UserNotifications

final class DownloadAppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        // Reconnects to transfers that continued without the app, also when no window is shown.
        _ = Downloads.shared
        // Must be set before launch ends, or the tap that launched the app is lost.
        UNUserNotificationCenter.current().delegate = self
        return true
    }

    func application(
        _ application: UIApplication, handleEventsForBackgroundURLSession identifier: String,
        completionHandler: @escaping () -> Void
    ) {
        Downloads.shared.handleBackgroundEvents(identifier: identifier, completion: completionHandler)
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        let content = response.notification.request.content
        let id = response.notification.request.identifier
        let target: NoticeTarget? = if let episode = content.userInfo[PodcastNotifier.episodeKey] as? String {
            .episode(episode)
        } else if let feed = content.userInfo[PodcastNotifier.feedKey] as? String {
            .feed(feed)
        } else if let track = content.userInfo[DownloadNotices.downloadKey] as? String {
            PodcastEpisode.feedID(of: track) == nil ? .downloads : .episode(track)
        } else {
            nil
        }
        Task { @MainActor in
            NoticeCenter.shared.setRead(true, id: id)
            OpenRequests.shared.target = target
        }
        completionHandler()
    }

    /// While the app is open, the entry waits in Obvestila and does not interrupt speech.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.list])
    }
}
