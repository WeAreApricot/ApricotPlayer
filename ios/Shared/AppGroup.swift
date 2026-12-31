import Foundation

/// The folder shared by the app, the share sheet and the widgets.
enum AppGroup {
    /// Every target derives it from APRICOT_ID, so a test build never meets the data of the real app.
    static var directory: URL? {
        guard let group = Bundle.main.object(forInfoDictionaryKey: "ApricotAppGroup") as? String, !group.isEmpty else { return nil }
        return FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
    }
}
