import Accessibility

/// Says the result of an action once, by voice and in braille.
@MainActor
enum BroadcastAnnouncement {
    static func post(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
