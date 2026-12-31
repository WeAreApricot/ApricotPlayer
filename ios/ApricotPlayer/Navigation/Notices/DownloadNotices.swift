import UIKit
import UserNotifications

/// Writes finished and failed downloads into Obvestila and, if the user wants, into the system.
@MainActor
enum DownloadNotices {
    static let settingKey = "notices.downloads"
    nonisolated static let downloadKey = "download"

    static func report(_ record: DownloadRecord) {
        guard let notice = AppNotice(record) else { return }
        let center = NoticeCenter.shared
        let isFailure = notice.kind == .downloadFailed
        // The notice of a new episode already says it; its row shows that the episode is on the device.
        let isAnnounced = record.isAutomatic == true && !isFailure
            && center.notices.contains { $0.id == AppNotice.episodeID(record.track.id) }
        guard !isAnnounced else { return }
        center.add([notice])
        // An interrupted transfer can still finish, so it does not disturb anyone yet.
        guard UserDefaults.standard.bool(forKey: settingKey), UIApplication.shared.applicationState != .active,
              record.state != .failed(.interrupted), isFailure || record.isAutomatic != true else { return }
        Task { await post(notice) }
    }

    private static func post(_ notice: AppNotice) async {
        let content = UNMutableNotificationContent()
        content.title = String(localized: notice.kindName)
        content.body = notice.title
        content.sound = .default
        content.threadIdentifier = "downloads"
        content.userInfo = [downloadKey: notice.trackID]
        try? await UNUserNotificationCenter.current().add(UNNotificationRequest(identifier: notice.id, content: content, trigger: nil))
    }
}
