import Accessibility
import Foundation

/// The common way to confirm a result by voice and in braille.
@MainActor
enum Announcer {
    /// The listener chose short announcements, which say only the value or the result.
    nonisolated static let shortKey = "announcements.short"

    static var isShort: Bool { UserDefaults.standard.bool(forKey: shortKey) }

    /// - Parameter isUrgent: for a result that arrives while the screen is changing and would otherwise be cut off.
    static func post(_ text: String, short: String? = nil, isUrgent: Bool = false) {
        var message = AttributedString(isShort ? short ?? text : text)
        if isUrgent { message.accessibilitySpeechAnnouncementPriority = .high }
        AccessibilityNotification.Announcement(message).post()
    }
}
