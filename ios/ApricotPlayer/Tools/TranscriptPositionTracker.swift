import SwiftUI

/// Follows playback on its own, so a time change does not rebuild a transcript with thousands of rows.
struct TranscriptPositionTracker: View {
    let track: Track
    let model: TranscriptModel
    @Environment(Player.self) private var player

    var body: some View {
        let position = player.current?.id == track.id ? player.elapsed : nil
        Color.clear
            .accessibilityHidden(true)
            .onChange(of: position, initial: true) { model.updatePosition(position) }
            .onChange(of: model.cues) { model.updatePosition(position) }
    }
}
