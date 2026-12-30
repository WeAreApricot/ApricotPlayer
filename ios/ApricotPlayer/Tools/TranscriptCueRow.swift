import SwiftUI

struct TranscriptCueRow: View {
    let cue: TranscriptCue
    let model: TranscriptModel
    let canClip: Bool
    let play: () -> Void
    let speak: () -> Void
    let clip: () -> Void

    var body: some View {
        let isCurrent = model.currentCueID == cue.id
        Button(action: play) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading) {
                    Text(cue.text)
                        .foregroundStyle(.primary)
                    Text(ToolText.clock(cue.start))
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .monospacedDigit()
                }
                Spacer()
                if isCurrent {
                    Image(systemName: "speaker.wave.2")
                }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(cue.text)
        .accessibilityValue(ToolText.spokenTime(cue.start))
        .accessibilityHint("Predvaja od te vrstice.")
        .accessibilityAddTraits(isCurrent ? [.isButton, .isSelected] : .isButton)
        .accessibilityAction(.default, play)
        .contextMenu {
            TranscriptCueActions(cue: cue, canClip: canClip, speak: speak, clip: clip)
        }
        .accessibilityActions {
            TranscriptCueActions(cue: cue, canClip: canClip, speak: speak, clip: clip)
        }
    }
}
