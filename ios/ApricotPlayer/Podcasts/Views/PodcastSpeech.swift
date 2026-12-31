import SwiftUI

enum PodcastSpeech {
    /// One short confirmation for speech and braille; it does not move focus.
    @MainActor
    static func announce(_ text: String, short: String? = nil) {
        Announcer.post(text, short: short)
    }
}
