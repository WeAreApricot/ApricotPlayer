import Foundation
import Security
import UserNotifications

/// Deletes everything ApricotPlayer keeps on the phone. Nothing outside the app is touched.
@MainActor
struct DataEraser {
    let session: AppSession
    let drive: DriveSyncModel

    /// Returns `false` when a part could not be deleted. The rest is still deleted.
    func run() async -> Bool {
        var problems: [String] = []
        func attempt(_ work: () throws -> Void) {
            do { try work() } catch { problems.append(ErrorLog.code(of: error)) }
        }

        RemoteSession.shared.disconnect()
        ExportCenter.shared.cancel()
        for account in [ServiceAccount.youtube, .spotify].compactMap(\.self) { attempt(account.signOut) }
        SpotifyPlayer.shared.clear()
        session.player.stop()
        session.player.clearQueue()
        // First, so an empty library never reaches the computers as a list of deletions.
        if drive.isConnected || drive.isSignedIn { await drive.disconnect() }
        if drive.isConnected { return false }

        // Stores keep their contents in memory and would write them back, so each one is emptied first.
        do { try await VaultModel.shared.signOut() } catch { problems.append(ErrorLog.code(of: error)) }
        for saved in VaultModel.shared.saved { attempt { try VaultModel.shared.delete(saved.title) } }
        let downloads = Downloads.shared
        downloads.remove(Set(downloads.records.map(\.id)))
        for source in IPTVStore.shared.sources { attempt { try IPTVStore.shared.remove(source) } }
        RecentChannels.shared.clear()
        do { try await PodcastStore.shared.erase() } catch { problems.append(ErrorLog.code(of: error)) }
        attempt { try RadioStore.shared.erase() }
        attempt { try SmartListStore.shared.erase() }
        attempt { try session.library.erase() }
        FolderStore.shared.removeAll()
        TempoStore.shared.removeAll()
        TransportMemory.shared.removeAll()
        NoticeCenter.shared.removeAll()

        attempt(removeSecrets)
        let folders: [URL] = [.documentsDirectory, .applicationSupportDirectory, .cachesDirectory, .temporaryDirectory]
        for folder in folders { attempt { try Self.empty(folder) } }
        if let shared = AppGroup.directory {
            // iOS keeps its own folders next to ours.
            for item in ["Inbox", ListeningState.fileName] { attempt { try Self.remove(shared.appending(path: item)) } }
        }
        if let domain = Bundle.main.bundleIdentifier { UserDefaults.standard.removePersistentDomain(forName: domain) }
        PhoneStores(session: session).reloadSettings()
        let center = UNUserNotificationCenter.current()
        center.removeAllPendingNotificationRequests()
        center.removeAllDeliveredNotifications()
        ErrorLog.shared.clear()
        for problem in problems { ErrorLog.shared.record(.deletion, code: problem) }
        session.publishListening()
        return problems.isEmpty
    }

    /// Every password and key of the app, also of parts that no longer exist.
    private func removeSecrets() throws {
        let status = SecItemDelete([kSecClass: kSecClassGenericPassword, kSecUseDataProtectionKeychain: true] as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else {
            throw NSError(domain: NSOSStatusErrorDomain, code: Int(status))
        }
    }

    private static func empty(_ folder: URL) throws {
        guard FileManager.default.fileExists(atPath: folder.path(percentEncoded: false)) else { return }
        var failure: (any Error)?
        for item in try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) {
            do { try remove(item) } catch { failure = error }
        }
        if let failure { throw failure }
    }

    private static func remove(_ item: URL) throws {
        do { try FileManager.default.removeItem(at: item) } catch CocoaError.fileNoSuchFile {}
    }
}
