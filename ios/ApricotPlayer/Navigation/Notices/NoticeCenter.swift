import Foundation
import Observation
import UserNotifications

/// The lasting list behind Obvestila.
@MainActor @Observable
final class NoticeCenter {
    static let shared = NoticeCenter()
    private static let maximum = 200

    private(set) var notices: [AppNotice] = []
    private(set) var message: String?

    @ObservationIgnored private let file: StoredFile<[AppNotice]>
    @ObservationIgnored private let withdraw: @MainActor ([String]) -> Void
    /// The file cannot be read before the first unlock. Until then nothing may replace it.
    @ObservationIgnored private var isReadable = false

    init(url: URL = .applicationSupportDirectory.appending(path: "Notices/notices.json"),
         withdraw: @escaping @MainActor ([String]) -> Void = { UNUserNotificationCenter.current().removeDeliveredNotifications(withIdentifiers: $0) }) {
        file = StoredFile(url: url)
        self.withdraw = withdraw
        read()
    }

    var unreadCount: Int { notices.count { !$0.isRead } }

    /// Puts the newest first and replaces older notices of the same item.
    func add(_ new: [AppNotice]) {
        guard !new.isEmpty else { return }
        read()
        let ids = Set(new.map(\.id))
        notices = Array((new + notices.filter { !ids.contains($0.id) }).prefix(Self.maximum))
        save()
    }

    func setRead(_ isRead: Bool, id: String) {
        guard let index = notices.firstIndex(where: { $0.id == id }), notices[index].isRead != isRead else { return }
        notices[index].isRead = isRead
        if isRead { withdraw([id]) }
        save()
    }

    /// Opening an episode anywhere means that its notice has been seen.
    func markRead(episodeID: String) { setRead(true, id: AppNotice.episodeID(episodeID)) }

    func markAllRead() {
        withdraw(notices.map(\.id))
        for index in notices.indices { notices[index].isRead = true }
        save()
    }

    func remove(_ id: String) {
        notices.removeAll { $0.id == id }
        withdraw([id])
        save()
    }

    func removeAll() {
        withdraw(notices.map(\.id))
        notices = []
        save()
    }

    /// Tries again when the list could not be read at launch.
    func reload() { read() }

    private func read() {
        guard !isReadable else { return }
        switch file.load() {
        case .missing: isReadable = true
        case .value(let saved):
            isReadable = true
            let ids = Set(notices.map(\.id))
            notices = Array((notices + saved.filter { !ids.contains($0.id) }).prefix(Self.maximum))
        case .damaged:
            isReadable = true
            message = String(localized: "Seznam obvestil je bil poškodovan in je shranjen v ločeni datoteki.")
        case .unavailable: break
        }
    }

    private func save() {
        guard isReadable else { return }
        do {
            try file.save(notices)
            message = nil
        } catch {
            message = String(localized: "Obvestil ni bilo mogoče shraniti. Preveri prostor na napravi.")
        }
    }
}
