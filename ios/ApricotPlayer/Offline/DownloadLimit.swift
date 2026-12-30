import Foundation

/// The space automatic downloads may use together.
enum DownloadLimit {
    static let key = "downloads.automaticLimit"
    /// Gigabytes; 0 means no limit.
    static let choices = [0, 1, 2, 5, 10, 20]

    static func bytes(from defaults: UserDefaults = .standard) -> Int64? {
        let gigabytes = defaults.integer(forKey: key)
        return gigabytes > 0 ? Int64(gigabytes) * 1_000_000_000 : nil
    }
}
