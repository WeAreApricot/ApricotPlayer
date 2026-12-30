import Foundation

enum NoticeText {
    static func unread(_ count: Int) -> String {
        count > 0 ? String(localized: "\(count) neprebranih") : String(localized: "Ni neprebranih")
    }
}
