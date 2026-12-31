import AVFoundation
import SwiftUI
import UIKit

/// Reads subtitles with VoiceOver when it runs, so speech settings and braille apply, otherwise with system speech.
@MainActor
final class SubtitleReader {
    private lazy var synthesizer = AVSpeechSynthesizer()
    private var hasSpoken = false
    private var lastText = ""

    func read(_ text: String) {
        let clean = text.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard clean != lastText else { return }
        lastText = clean
        guard !clean.isEmpty else { return }
        if UIAccessibility.isVoiceOverRunning {
            AccessibilityNotification.Announcement(clean).post()
        } else {
            hasSpoken = true
            synthesizer.speak(AVSpeechUtterance(string: clean))
        }
    }

    func stop() {
        lastText = ""
        if hasSpoken { synthesizer.stopSpeaking(at: .immediate) }
    }
}
