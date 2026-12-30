import Foundation

/// Counts downloads started on this device in the last 24 hours, so the account stays under the AudioVault limit.
struct VaultDownloadLedger: Codable, Equatable, Sendable {
    private(set) var starts: [Date] = []

    private static let key = "vault.downloadStarts"

    func count(at now: Date = .now) -> Int {
        starts.count { Self.isRecent($0, now) }
    }

    mutating func record(at now: Date = .now) throws {
        starts.removeAll { Self.isRecent($0, now) == false }
        guard starts.count < VaultLimits.downloadsPerDay else { throw VaultError.dailyLimit }
        starts.append(now)
    }

    /// The last request turned out not to count.
    mutating func giveBack() {
        if starts.isEmpty == false { starts.removeLast() }
    }

    private static func isRecent(_ date: Date, _ now: Date) -> Bool {
        date > now.addingTimeInterval(-24 * 60 * 60)
    }

    static func load(from defaults: UserDefaults) -> VaultDownloadLedger {
        guard let data = defaults.data(forKey: key) else { return VaultDownloadLedger() }
        return (try? JSONDecoder().decode(Self.self, from: data)) ?? VaultDownloadLedger()
    }

    func save(to defaults: UserDefaults) {
        defaults.set(try? JSONEncoder().encode(self), forKey: Self.key)
    }
}
