import Foundation

enum NoticeText {
    static func unread(_ count: Int) -> String {
        guard count > 0 else { return String(localized: "Ni neprebranih") }
        return switch count % 100 {
        case 1: String(localized: "\(count) neprebrano")
        case 2: String(localized: "\(count) neprebrani")
        case 3, 4: String(localized: "\(count) neprebrana")
        default: String(localized: "\(count) neprebranih")
        }
    }
}
