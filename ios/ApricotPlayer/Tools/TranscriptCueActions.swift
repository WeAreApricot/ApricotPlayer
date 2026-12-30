import SwiftUI

struct TranscriptCueActions: View {
    let cue: TranscriptCue
    let canClip: Bool
    let speak: () -> Void
    let clip: () -> Void

    var body: some View {
        Button("Preberi na glas", systemImage: "speaker.wave.2", action: speak)
        Button("Kopiraj besedilo", systemImage: "doc.on.doc", action: copy)
        if canClip {
            Button("Izreži ta odlomek", systemImage: "scissors", action: clip)
        }
    }

    private func copy() {
        UIPasteboard.general.string = cue.text
        AccessibilityNotification.Announcement(String(localized: "Kopirano")).post()
    }
}
