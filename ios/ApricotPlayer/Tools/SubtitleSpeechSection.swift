import AVFoundation
import SwiftUI

struct SubtitleSpeechSection: View {
    let track: Track
    let cues: [TranscriptCue]
    @Environment(Player.self) private var player
    @AppStorage("tools.subtitleSpeechRate") private var rate = Double(AVSpeechUtteranceDefaultSpeechRate)
    @State private var speaker = SubtitleSpeaker.shared

    var body: some View {
        Section {
            Button(action: toggle) {
                Label(
                    speaker.trackID == track.id ? "Ustavi branje podnapisov" : "Beri podnapise med predvajanjem",
                    systemImage: speaker.trackID == track.id ? "speaker.slash" : "speaker.wave.2"
                )
            }
            EffectSlider(
                title: "Hitrost branja", value: $rate, range: 0.3...0.8, step: 0.05,
                valueText: rate.formatted(.percent.precision(.fractionLength(0)))
            )
        } footer: {
            Text("Sistemski glas bere v jeziku prepisa. Branje se nadaljuje, ko zapreš prepis, in se konča ob menjavi posnetka.")
        }
        .onChange(of: rate, initial: true) { speaker.rate = rate }
    }

    private func toggle() {
        if speaker.trackID == track.id {
            speaker.stop()
        } else {
            if player.current?.id != track.id { player.play(track) }
            speaker.start(track: track, cues: cues, player: player)
        }
    }
}
