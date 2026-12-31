import Foundation

enum VaultLimits {
    static let page = 8 * 1024 * 1024
    static let download: Int64 = 8 * 1024 * 1024 * 1024
    static let extracted: UInt64 = 16 * 1024 * 1024 * 1024
    static let entries = 10_000
    /// The list of files in a season package is nearly always inside this last piece.
    static let packageTail: Int64 = 256 * 1024
    static let packageList: Int64 = 65 * 1024 * 1024
    /// Recordings that were played to the end of their transfer, kept for the next time.
    static let listeningCache: Int64 = 1024 * 1024 * 1024
    /// Stated in the AudioVault FAQ. Accounts that go over it are blocked.
    static let downloadsPerDay = 25

    private static let reserve: Int64 = 200 * 1024 * 1024

    static func hasSpace(for size: Int64) -> Bool {
        let values = try? URL.documentsDirectory
            .resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        guard let free = values?.volumeAvailableCapacityForImportantUsage, free > 0 else { return true }
        return size < free - reserve
    }
}
