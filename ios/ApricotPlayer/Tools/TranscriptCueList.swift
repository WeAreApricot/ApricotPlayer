import SwiftUI

struct TranscriptCueList: View {
    let track: Track
    let model: TranscriptModel
    let canClip: Bool
    let focusedCue: AccessibilityFocusState<Int?>.Binding
    let clip: (TranscriptCue) -> Void
    @Environment(Player.self) private var player

    var body: some View {
        Section("Prepis") {
            if model.matches.isEmpty {
                ContentUnavailableView.search
            }
            ForEach(model.matches) { cue in
                TranscriptCueRow(
                    cue: cue,
                    model: model,
                    canClip: canClip,
                    play: { play(cue) },
                    speak: { SubtitleSpeaker.shared.speakOnce(cue, in: model.cues) },
                    clip: { clip(cue) }
                )
                .accessibilityFocused(focusedCue, equals: cue.id)
                .id(cue.id)
            }
        }
    }

    private func play(_ cue: TranscriptCue) {
        // For the current track this seeks and resumes. A plain seek would do nothing after a stop.
        player.play(track, at: cue.start)
    }
}
