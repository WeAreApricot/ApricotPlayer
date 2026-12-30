import SwiftUI
import WidgetKit

struct PlaybackControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: WidgetKind.playbackControl, provider: ListeningValueProvider()) { state in
            ControlWidgetToggle("ApricotPlayer", isOn: state.isPlaying, action: SetPlaybackIntent()) { isPlaying in
                Label(isPlaying ? "Predvaja" : "Ustavljeno", systemImage: isPlaying ? "pause.fill" : "play.fill")
                    .controlWidgetActionHint(isPlaying ? "Ustavi" : "Predvajaj")
            }
        }
        .displayName("Predvajaj ali ustavi")
        .description("Nadaljuje ali ustavi poslušanje v ApricotPlayerju.")
    }
}
