import Accessibility

enum VaultAnnouncement {
    /// Says a result once through VoiceOver and braille.
    @MainActor static func post(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
