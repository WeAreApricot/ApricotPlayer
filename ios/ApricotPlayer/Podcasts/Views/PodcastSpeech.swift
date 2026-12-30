import SwiftUI

enum PodcastSpeech {
    /// One short confirmation for speech and braille; it does not move focus.
    static func announce(_ text: String) {
        AccessibilityNotification.Announcement(text).post()
    }
}
